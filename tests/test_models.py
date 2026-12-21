import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest

REPO = Path(__file__).resolve().parents[1]


class Router(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path == '/health':
            body = {'status': 'ok'}
        elif self.path == '/models' and self.headers.get('Authorization') == 'Bearer local-test':
            body = {'data': self.server.models}
        else:
            self.server.unexpected.append(self.path)
            self.send_error(403)
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())


class ModelStatusTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        self.router = ThreadingHTTPServer(('127.0.0.1', 0), Router)
        self.router.unexpected = []
        self.addCleanup(self.router.server_close)
        threading.Thread(target=self.router.serve_forever, daemon=True).start()
        self.addCleanup(self.router.shutdown)
        config = home / '.config/omaai'
        config.mkdir(parents=True)
        (config / 'key').write_text('local-test\n')
        (config / 'env').write_text(
            f'OMAAI_API_KEY_FILE={config}/key\nOMAAI_MODELS_PRESET={config}/models.ini\n'
            f'OMAAI_PORT={self.router.server_port}\n')
        fake = home / 'systemctl'
        fake.write_text('#!/bin/sh\nif [ "$2" = show ]; then echo 42; fi\n')
        fake.chmod(0o755)
        self.env = dict(os.environ, HOME=str(home), PATH=f'{home}:{os.environ["PATH"]}')

    def status(self):
        out = subprocess.check_output([REPO / 'bin/omaai', 'status'], env=self.env)
        self.assertNotIn(b'local-test', out)
        return json.loads(out)

    def test_switch_tracks_live_model_without_waking_any_other_model(self):
        first = {'id': 'first', 'status': {'value': 'loaded'}}
        second = {'id': 'a "quoted" model', 'status': {'value': 'unloaded'}}
        self.router.models = [first, second]
        self.assertEqual(self.status()['model'], first['id'])
        first['status'] = {'value': 'unloaded', 'evicted': True}
        second['status']['value'] = 'loading'
        status = self.status()
        self.assertEqual((status['model'], status['modelState']), (second['id'], 'loading'))
        second['status']['value'] = 'loaded'
        self.assertEqual(self.status()['modelState'], 'loaded')
        self.assertEqual(self.router.unexpected, [])

    def test_web_ui_remains_available_when_no_weights_are_resident(self):
        model = {'id': 'first', 'status': {'value': 'sleeping'}}
        self.router.models = [model]
        status = self.status()
        self.assertTrue(status['ready'])
        self.assertEqual(status['modelState'], 'sleeping')
        model['status']['value'] = 'unloaded'
        status = self.status()
        self.assertTrue(status['ready'])
        self.assertEqual(status['modelState'], 'idle')
        self.assertNotEqual(status['model'], model['id'])
        self.assertEqual(self.router.unexpected, [])
