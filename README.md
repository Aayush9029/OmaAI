<p align="center">
  <img src="assets/omaai-panel.png" width="100%" alt="OmaAI native Omarchy panel with model power switch, resource usage, and API endpoints">
</p>

<h1 align="center">OmaAI</h1>

<p align="center">Control local llama.cpp models from the Omarchy bar.</p>

## Install

Install llama.cpp and point OmaAI at a local GGUF file.

```bash
git clone https://github.com/Aayush9029/OmaAI.git
cd OmaAI
./install.sh ~/Models/your-model.gguf
```

## Use

```bash
omaai status
omaai start|stop|restart
```

Click the sparkle in the Omarchy bar to start or stop the server and see the active model, endpoints and resource use. Choose **Open chat** to start a conversation. If the web app asks for a key, use **Copy API key** in the panel.

The default OpenAI-compatible endpoint is `http://127.0.0.1:8080/v1`. Send requests to model `omaai`.

## Switch models

Use a llama.cpp build with [router support](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md#using-multiple-models). Create `~/.config/omaai/models.ini` with absolute paths to your GGUF files. For a split model, point to the first shard.

```ini
version = 1

[*]
n-gpu-layers = 999
flash-attn = on
parallel = 1
ctx-size = 32768

[general]
model = /path/to/general.gguf
alias = omaai

[writer]
model = /path/to/writer.gguf
ctx-size = 4096
```

Set `OMAAI_MODELS_PRESET="$HOME/.config/omaai/models.ini"` in `~/.config/omaai/env`. Run `systemctl --user try-restart omaai.service` to apply it to a running server without changing your login preference.

With the server running, click a row under **Models** or use the arrow keys and press Enter. The router finishes active requests and unloads the previous model before loading the next one. **Open chat** starts a new chat with the selected model. Existing tabs keep their own selection.

You can also switch from the terminal. With the example preset above, these commands load the writer and open it in the web app.

```bash
omaai switch writer
omaai open
```

The panel follows model changes made by the web app and API clients. Clients can request a section name or alias. Selecting a model leaves the server’s login preference unchanged.

Keep context size, GPU settings, templates and sampling options in the preset. To return to the original single model, remove the `OMAAI_MODELS_PRESET` line and restart the service.

## What gets installed

```text
~/.local/bin/omaai*                                    controller and launcher
~/.config/systemd/user/omaai.service                   llama.cpp user service
~/.config/omarchy/plugins/io.github.aayush9029.omaai/  menu-bar plugin
~/.config/omaai/                                       model path, private API key and settings
```

The power switch remembers your choice. Turning it on starts the server and enables it at login. Turning it off unloads the model and keeps the server off after a restart. New installations start off. Reinstalling preserves this preference.

The panel follows the Omarchy theme and supports arrow keys (or h/j/k/l), Tab, Enter/Space, and Escape.

## Hardware profile

The single-model default uses full GPU offload, Flash Attention, and one 32K-context slot. It is tested on a Framework Desktop Ryzen AI Max+ 395 / Radeon 8060S, but works with any llama.cpp-supported GPU.

Built on [llama.cpp](https://github.com/ggml-org/llama.cpp). OmaAI does not download or redistribute model weights.
