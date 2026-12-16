
# Local AI Workstation Operations Manual

**Hardware Envelope:**
* **OS:** Linux Mint 27 (X11)
* **CPU / RAM:** AMD Ryzen 9 5900X | 32 GB DDR4
* **GPU / VRAM:** NVIDIA RTX 3080 | **10 GB GDDR6X** (Hard ceiling: ~8.5–9.0 GB usable after X11/desktop overhead)
* **Storage:** 1 TB NVMe (OS/Apps) + 2 TB NVMe (Models/Datasets)

---

## 1. Stack Architecture & Role Separation

Never overlap tools doing the same job. Each component in this stack has one strict operational responsibility:

| Component | Deployment | Primary Role | When to Run |
| :--- | :--- | :--- | :--- |
| **Ollama** | Docker (`:11434`) | **Headless Inference Engine.** Loads GGUF weights into VRAM and serves an OpenAI-compatible API (`[http://127.0.0.1:11434/v1](http://127.0.0.1:11434/v1)`). | Always-on background service during normal workstation use. |
| **Open WebUI** | Docker (`:3000`) | **Browser Chat & RAG Interface.** Multi-session chat, document/PDF ingestion (RAG), web search integration, and prompt presets. | Always-on background container (uses negligible RAM; zero VRAM). |
| **Hermes Agent** | Native CLI / Desktop (`~/.hermes`) | **Autonomous Execution Agent.** Shell commands, file operations, multi-step tool calling, and self-improving skills loop. | On-demand via `hermes` (CLI) or `hermes desktop` (GUI). |
| **Unsloth Studio** | Native Desktop App | **Model Factory (Fine-Tuning & GGUF Export).** QLoRA training on custom datasets and exporting weights to `.gguf`. | **Exclusive mode only.** Stop Ollama first before launching training or heavy testing. |

### Pipeline Flow
```text
[Unsloth Studio] ──(Trains & Exports .gguf)──► [Ollama Docker] ──(Serves API :11434)──┬──► [Open WebUI] (Chat / Docs / RAG)
                                                                                     └──► [Hermes Agent] (CLI / Tools / Automation)
```

---

## 2. Standard Operating Procedure: VRAM Discipline (10 GB Rule)

X11/Cinnamon consumes ~500 MB–1 GB of VRAM at idle. Exceeding ~9 GB total allocation causes immediate Out-Of-Memory (OOM) crashes or severe PCIe RAM-offload throttling.

### Pre-Flight & Switching Commands
* **Check live GPU memory allocation:**
  ```bash
  nvidia-smi
  ```
* **Check what Ollama currently holds in VRAM:**
  ```bash
  docker exec ollama ollama ps
  ```
* **Unload active model from VRAM without killing the container:**
  ```bash
  docker exec ollama ollama stop <model_name>
  ```
* **Full VRAM purge before Unsloth training:**
  ```bash
  docker stop ollama
  ```
  *(Restart with `docker start ollama` once Unsloth training and GGUF export complete).*

---

## 3. Model Matrix (RTX 3080 10 GB Optimized)

### A. Inference Models (Run via Ollama)
Always use **4-bit quantization (`Q4_K_M`)** to balance intelligence, token speed, and context window headroom.

| Task / Workload | Recommended Model | VRAM Footprint | Notes & Operational Role |
| :--- | :--- | :--- | :--- |
| **Hermes Agent (Primary)** | `qwen3.5:4b` (or `qwen2.5-coder:7b`) | ~3.5 – 5.0 GB | **Best tool-calling & bash reliability.** Leaves 4–6 GB VRAM free for the large KV cache required by agentic loops. |
| **Heavy Reasoning / Coding** | `qwen3.5:9b` (`Q4_K_M`) | ~6.5 GB | Maximum smarts on 10 GB VRAM. Cap context length to `8192`–`16384` tokens to avoid RAM spill. |
| **Multimodal (Vision / OCR)** | `gemma4:e4b` (or `qwen3.5:4b-vl`) | ~4.5 – 5.5 GB | Use for screenshot analysis, diagram reading, and general prose/translation. |
| **RAG Embeddings (Open WebUI)** | `nomic-embed-text` (or `bge-m3`) | ~0.3 – 0.6 GB | Dedicated embedding model for indexing local Markdown/PDF knowledge bases in Open WebUI. |

### B. Training Base Models (Run via Unsloth Studio)
* **Sweet Spot:** `unsloth/Qwen3.5-4B` (4-bit QLoRA). Trains fast, uses ~4.5–6.5 GB VRAM depending on sequence length, zero OOM risk.
* **Upper Ceiling:** `unsloth/Qwen3.5-9B` (4-bit QLoRA). Requires strict memory discipline (see Section 5).
* **Do Not Train:** `12B+` models (will OOM or thrash system RAM).

---

## 4. Service Configuration & Integration

### A. Ollama + Open WebUI (Docker)
Ensure Ollama exposes its API to containers/host and preserves enough context for agentic work:
* **Recommended Ollama Environment Variables:**
  * `OLLAMA_HOST=0.0.0.0:11434` (Allows Open WebUI container to reach Ollama reliably)
  * `OLLAMA_FLASH_ATTENTION=1` (Reduces KV-cache VRAM usage at long context lengths)
  * `OLLAMA_KV_CACHE_TYPE=q8_0` (Cuts context memory footprint nearly in half with negligible quality loss)
  * `OLLAMA_KEEP_ALIVE=5m` (Automatically frees VRAM 5 minutes after last request)
* **Open WebUI Connection:** Point `OLLAMA_BASE_URL` to `[http://host.docker.internal:11434](http://host.docker.internal:11434)` (or host LAN IP `http://<host-ip>:11434`, without `/api`). Set `nomic-embed-text` as the RAG embedding model under **Admin Panel > Settings > Documents**.

### B. Hermes Agent (`~/.hermes`)
Install via the official native script (avoids AppImage FUSE issues and keeps dependencies isolated in `~/.hermes`):
```bash
curl -fsSL https://hermesagent.com/install.sh | bash
```

**Wiring Hermes to Local Ollama:**
1. Run `hermes setup` (or `hermes model`).
2. Select **Custom endpoint (self-hosted / OpenAI-compatible)**.
3. Set Base URL: `[http://127.0.0.1:11434/v1](http://127.0.0.1:11434/v1)`
4. Leave API key blank.
5. Select your local Qwen model (`qwen3.5:4b` or `qwen2.5-coder:7b`).
6. Verify health anytime with:
   ```bash
   hermes doctor
   ```

> **Context Length Warning for Hermes:** Hermes Agent injects system prompts, tool schemas, and skill definitions on every turn, requiring large context windows (`32k–64k` tokens). Use `qwen3.5:4b` with `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0` so a 32k+ context window stays completely inside your 10 GB VRAM.

---

## 5. Unsloth Fine-Tuning & Deployment Workflow

### Mandatory 10 GB Training Hyperparameters
When configuring a training run in Unsloth Studio's **Train** tab:
* **Quantization:** `4-bit` (QLoRA) — mandatory for 7B–9B; recommended for 4B.
* **Batch Size (`per_device_train_batch_size`):** `1` or `2`
* **Gradient Accumulation (`gradient_accumulation_steps`):** `4` or `8`
* **Max Sequence Length (`max_seq_length`):** `2048` (safe ceiling for 9B) or `4096` (safe for 4B).
* **Optimizer:** `adamw_8bit`

### Exporting Custom Models to Ollama
1. After training finishes in Unsloth Studio, go to the run's **Export** menu.
2. Export as **GGUF (`Q4_K_M`)** to a local folder on your 2 TB NVMe.
3. Create a `Modelfile` alongside the exported `.gguf` (ensure the `TEMPLATE` matches the exact chat template used during training—e.g., ChatML for Qwen):
   ```dockerfile
   FROM ./my-finetuned-qwen3.5-4b.Q4_K_M.gguf
   PARAMETER temperature 0.7
   PARAMETER num_ctx 16384
   ```
4. Import into your Ollama Docker container:
   ```bash
   docker cp ./my-finetuned-qwen3.5-4b.Q4_K_M.gguf ollama:/tmp/
   docker cp ./Modelfile ollama:/tmp/
   docker exec ollama ollama create custom-qwen -f /tmp/Modelfile
   docker exec ollama rm /tmp/my-finetuned-qwen3.5-4b.Q4_K_M.gguf /tmp/Modelfile
   ```
5. The model `custom-qwen` is now immediately selectable in both **Open WebUI** and **Hermes Agent**.

---

## 6. Quick Decision Matrix

* **"I want to chat, brainstorm, or query my local PDFs/notes."** $\rightarrow$ **Open WebUI** (`qwen3.5:9b` for deep text, `nomic-embed-text` for RAG).
* **"I want an agent to execute terminal commands, write scripts, or manage files."** $\rightarrow$ **Hermes Agent** (`qwen3.5:4b` with Flash Attention + 32k context).
* **"I want to bake custom behavior, tone, or domain knowledge into permanent weights."** $\rightarrow$ Stop Ollama $\rightarrow$ **Unsloth Studio** (4-bit QLoRA on `Qwen3.5-4B`) $\rightarrow$ Export `Q4_K_M` GGUF $\rightarrow$ Import to Ollama.
