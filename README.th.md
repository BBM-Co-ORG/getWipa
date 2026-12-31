🌐 [English](README.md) | **ภาษาไทย**

# Wipa (วิภา) — Voice Intelligence for macOS

**Wipa (วิภา)** เป็นแอป Native macOS (Swift + SwiftUI) ที่ออกแบบในสไตล์ **Quiet Luminance & Liquid Glass** รวม 3 เวิร์กโฟลว์ด้านเสียงและผู้ช่วยอัจฉริยะไว้ในแอปเดียว รองรับภาษา **ไทย / English** เต็มรูปแบบทั้งหน้าจอแอปและเมนู macOS

📖 **[อ่านคู่มือการใช้งาน macOS ฉบับสมบูรณ์ (ภาษาไทย)](docs/USER_GUIDE_MACOS.th.md)** · **[Read macOS English User Guide](docs/USER_GUIDE_MACOS.md)**

---

## ความสามารถหลัก (v0.4.0-preview.11)

### 1. พิมพ์เสียงทันที (Quick Dictate — `⌥ ขวา` กดค้าง / `⌥D`)
- **Hold-to-Talk & Hands-Free Lock:** กด `⌥ ขวา` (หรือ `Fn` / `⌘ ขวา` / `⌃ ขวา`) ค้างไว้แล้วพูด ปล่อยมือปุ๊บวางข้อความทันที หรือแตะ 2 ทีเพื่อล็อกโหมดแฮนด์ฟรี และกด `Esc` ยกเลิกได้ตลอดเวลา
- **App-Aware Smart Tone & AI Prompt Mode:** อ่านแอปที่เปิดอยู่ + ชื่อหน้าต่าง + ข้อความรอบเคอร์เซอร์เพื่อปรับโทนอัตโนมัติ (แชท LINE/Slack, อีเมล Mail/Docs, โค้ด VS Code/Terminal และจัดโครงสร้าง Prompt สำหรับแชท AI และ AI Agent)
- **Voice Edit Selection:** คลุมข้อความเดิมในแอปไหนก็ได้แล้วพูดคำสั่งแก้ (เช่น แปลภาษา, ปรับให้สุภาพ, สรุปสั้นลง) -> วางทับให้ตรงนั้นทันที
- **Fast Polish Mode (`เร็วสุด ⚡`) + Backtrack ไทย-อังกฤษ:** ตัดคำฟุ่มเฟือยและท่อนที่พูดเปลี่ยนใจกลางประโยค วางข้อความสั้นใน `< 0.1 วิ` พร้อม **คืนค่า Clipboard เดิม** หลัง Auto-Paste และมีเสียงสัญญาณเบาๆ (Earcon)
- **Voice Snippets & Voice Auto-Submit:** พูดคีย์เวิร์ดเพื่อแทรกข้อความหลายบรรทัดพร้อมตัวแปร `{{date}}`, `{{time}}`, `{{weekday}}` และพูด *"ส่งเลย"* / *"send it"* ท้ายประโยคเพื่อกด Enter ส่งเข้าแชทอัตโนมัติ

### 2. บันทึก & สรุปการประชุมไร้บอท (Voice Notes & Meetings — `⌘⇧R`)
- **อัดเสียงไร้บอท 3 โหมด:** `ไมค์+ในเครื่อง`, `ในเครื่อง` (System Audio ผ่าน `ScreenCaptureKit`), และ `ไมค์` (ใช้ได้แม้ใส่หูฟัง)
- **Auto Meeting Detection, Silence Guard & ระบบกันงบบานปลาย:** ตรวจจับการประชุมอัตโนมัติ (Zoom, Google Meet, Microsoft Teams, Slack Huddle, FaceTime, Discord) ผ่าน `CoreAudio` + หน้าต่างแอปเพื่อถามก่อนเริ่มอัด พร้อม **นับถอยหลัง 10 วิ แล้วหยุดอัดอัตโนมัติ** เมื่อเงียบต่อเนื่อง (`3 / 5 / 10 นาที`) หรือจับลูปข้อความซ้ำจากเสียงรบกวน (Whisper hallucination), มี **เพดานเวลาอัดสูงสุด** (`2 / 4 / 6 / 8 ชม.`) และข้ามการเรียก Paid AI สรุปอัตโนมัติเมื่อหยุดเองหรือไฟล์ยาว >2 ชม. เพื่อให้ลบช่วงเงียบก่อนได้
- **ซับแปลวิดีโอ & ประชุมสด 2 ภาษาแบบเรียลไทม์ (~1 วิ):** เปิดแถบซับลอย 2 ภาษา (ต้นฉบับ + คำแปล แบบ Stream-Only ไม่เขียนดิสก์) ทับวิดีโอที่กำลังเล่น (YouTube / หนัง VLC / คอร์ส) หรือเปิดควบคู่ระหว่างอัดประชุม แสดงย้อนหลัง **2–3 ท่อนแบบ wrap + auto-scroll**, ปรับความยาวช่วงเงียบได้ (`0.6s–3.0s`), และแยกสีเมื่อเปลี่ยนคนพูดด้วย **TitaNet (`S1/S2/...`)** เลือกสลับได้ระหว่าง **Apple สตรีมสด (~1 วิ สลับภาษาทันที)** กับ **Local Whisper** (รองรับพูดปนภาษา/หนังเสียงดนตรีดัง) และตัวแปล **Apple ออฟไลน์ (~0.15 วิ ฟรี)** หรือ **Wipa AI** พร้อมแถบวัดเวลา 3 ช่วง (`รับเสียง → ถอดคำ → แปล`), ประวัติย้อนหลัง, และบันทึกเก็บลงคลังได้
- **Floating Meeting Mini-Bar:** ย่อหน้าต่างใหญ่หลบอัตโนมัติเหลือแถบลอย Liquid Glass (แนวนอน/แนวตั้ง) พร้อมหน้าต่างลูกแบบคลิกทะลุพื้นที่ว่างสำหรับ **Live Transcript**, **แกลเลอรีสไลด์ลอย (เปิด/ปิดได้ เรียงใหม่สุดก่อน)**, ปุ่มพัก/ต่อ, ไฮไลต์ (`⌘⇧H`), ยกเลิกพร้อมยืนยัน และหยุดสรุป
- **เก็บสไลด์อัตโนมัติ, Selective Framing (`ตัดแถบเบราว์เซอร์` / `พื้นที่สไลด์`), Live Monitor & Slide OCR (`⌥S`):** เลือกเก็บ **ทั้งหน้าจอ (เลือกจอได้หลายจอและซ่อน Wipa อัตโนมัติ)**, **เฉพาะหน้าต่างที่เลือก** (พร้อมพรีวิวภาพหน้าต่างจริง, กันจับผิดหน้าต่างข้าม Space, และข้ามภาพว่าง/สีดำเมื่อสลับไปแอปอื่น), หรือ **ล็อกพื้นที่สไลด์ (Slide Area)** ที่ยึดตามหน้าต่างอัตโนมัติเพื่อตัดแถบ Chrome เมนู Zoom และแผงผู้เข้าร่วมออกทั้งตอนเก็บอัตโนมัติและเก็บเอง มาพร้อม **แถบ Live Watching Monitor** ในแกลเลอรีลอย, ปุ่ม **ติดดาวสไลด์**, จับสไลด์เปลี่ยนหน้าไวใน 1 รอบนิ่ง, และตัดสไลด์ซ้ำด้วย `dHash` อ่านข้อความด้วย **OpenThai OCR / Typhoon OCR**, **Gemini Vision**, **Claude Vision** หรือ **Apple Vision On-Device** ส่งเข้าสรุป ค้นหา และ `Ask Wipa`
- **Local Speaker Diarization, ถอดเสียงใหม่เฉพาะช่วง & ตัวเล่นเสียงลื่นไหล:** แยกผู้พูดจากโทนเสียงจริงออฟไลน์ (Pyannote 3.0 + TitaNet), คลิกเปลี่ยนชื่อผู้พูดครั้งเดียวอัปเดตทั้งเทปและสรุป, แถบเครื่องมือ Transcript แบบปักหมุด + `LazyVStack` สลับหน้าได้ทันที, เล่น/พัก (**Pause/Resume**) และ **กรอหน้า/หลัง ±10 วิ** พร้อมแถบกำลังเล่น, **ถอดเสียงใหม่เฉพาะท่อนหรือเฉพาะช่วงเวลา**, และ **เลือกหลายท่อน (`Shift+คลิก` เพิ่ม/ลดช่วง + `เลือกถึงท้าย`) เพื่อลบ (พร้อมยืนยัน) หรือถอดเสียงใหม่พร้อมกัน**
- **ส่งออก 1 คลิก (`⌘⇧E`):** คัดลอกสำหรับ LINE/Slack, ส่งออก Markdown พร้อมรูปสไลด์ลง `~/Documents/WipaNotes`, และสร้างร่างอีเมล Follow-up ใน Apple Mail

### 3. ผู้ช่วยวิภา (Wipa Assistant — `⌥A`), แดชบอร์ดค่าใช้จ่าย AI และปลั๊กอิน Wasm
- สั่งงานด้วยเสียงหรือข้อความให้สร้างรายการงาน, เพิ่ม **Apple Reminders**, สร้างนัดใน **Apple Calendar**, ร่างอีเมลใน **Apple Mail**, บันทึกโน้ต Markdown, รัน **macOS Shortcuts** และส่ง **Webhook** (n8n / Make / Backend)
- **ระบบควบคุมค่าใช้จ่าย & แดชบอร์ด AI (SQLite WAL — ดู [`docs/COST_CONTROL.md`](docs/COST_CONTROL.md)):** ติดตามทุกการเรียก LLM, ASR, Slide OCR และ CLI (รวม Gemini Audio input tokens และ Anthropic cache creation 1.25×) พร้อมช่องกรอกงบตามสกุลเงิน `THB / USD`, ปรับเรต `1 USD = ฿...` เองได้, **Hard Monthly Budget Cap** ครอบคลุมทั้ง LLM & Slide OCR, **Auto-Fallback ไป Local**, แจ้งเตือนเชิงรุก **80% / 100%**, เพดาน Output Tokens (`8192`), **ปุ่มยอดใช้จ่ายบน Toolbox & Sidebar**, ป้ายค่าใช้จ่ายบนทุก **Dictation** & **โน้ตประชุม**, และ **ประมาณการค่า API ล่วงหน้า** บนเมนูสรุป/แปล
- **ปลั๊กอิน Wasm แบบ Sandbox (`wasmi`):** รันปลั๊กอิน `.wasm` (ABI v1) ภายนอกพร้อมจำกัด Fuel และ RAM แบบไม่เข้าถึงไฟล์/อินเทอร์เน็ต ได้โดยตรงจาก **ตั้งค่า > เชื่อมต่อ > Wasm Plugins**

---

## เครื่องยนต์เสียงและ AI ที่รองรับ
- **ถอดเสียง & แยกผู้พูด (ASR + Diarization):** **OpenThai 2.0 ASR Streaming** (WebSocket `/v1/live` + Pyannote/TitaNet Diarization `/v1/transcribe_diarized`), **Local Whisper Multilingual** (`sherpa-onnx-whisper-turbo` สำหรับไทยปนอังกฤษออฟไลน์ 100% พร้อมปุ่ม 1-Click Install / Update / Delete ในหน้าตั้งค่า), Apple Speech On-Device (รองรับไฟล์ยาวอัตโนมัติ), Gemini Audio API, OpenAI Whisper
- **อ่านข้อความบนสไลด์ (Slide OCR):** OpenThai OCR (`iapp/openthai2.0-ocr-markdown`, `2.1`), Typhoon OCR (`scb10x/typhoon-ocr-7b`, `1.5-2b`) ผ่าน Ollama / llama.cpp / vLLM, **Gemini Vision**, **Claude Vision** และ **Apple Vision On-Device** ออฟไลน์
- **ประมวลผล/เกลาคำ/สรุป (LLM & Per-Task Routing):** เลือกโมเดลแยกอิสระสำหรับ **Quick Text**, **สรุปประชุม**, และ **ผู้ช่วยวิภา** รองรับ **Antigravity CLI (`agy`)**, **Claude Code CLI (`claude -p`)**, **Codex CLI (`codex exec`)**, **OpenThai 2.0 (Ollama / vLLM)**, **Google Gemini API**, **Anthropic Claude API**, **OpenAI API**, **OpenAI/Anthropic-Compatible API** และโหมด **On-Device** ออฟไลน์

---

## ดาวน์โหลดเวอร์ชัน Preview

| แพลตฟอร์ม | สถานะ | ดาวน์โหลด |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon, macOS 14+) | **เปิดให้ทดลองแล้ว (`v0.4.0-preview.11`)** | [GitHub Releases](https://github.com/BBM-Co-ORG/getWipa/releases) |
| **Windows / Android / iOS** | อยู่ในแผนพัฒนา | เร็วๆ นี้ |

### วิธีติดตั้งบน macOS
1. ดาวน์โหลดไฟล์ `.dmg` หรือ `.zip` ล่าสุดได้ที่ **[GitHub Releases](https://github.com/BBM-Co-ORG/getWipa/releases)**
2. เปิดไฟล์ `.dmg` แล้วลาก **Wipa.app** ไปวางในโฟลเดอร์ **Applications** (หรือแตกไฟล์ `Wipa-*.zip` แล้วย้ายไปที่ `/Applications`)
3. เนื่องจากเวอร์ชัน Preview นี้ยังเป็น Ad-hoc Signed (ยังไม่ผ่าน Apple Notarization) ให้รันคำสั่งนี้ใน Terminal ครั้งแรกเพื่อปลดล็อก Gatekeeper ก่อนเปิดใช้งาน:
   ```bash
   xattr -cr /Applications/Wipa.app
   open /Applications/Wipa.app
   ```

---

## การสร้างและเปิดใช้งานจากซอร์สโค้ด (macOS 14+)

```bash
./scripts/build-macos.sh
open build/Wipa.app
```

### ติดตั้งโมเดล Local ASR ออฟไลน์ (OpenThai 2.0 + Local Whisper Multilingual — เก็บโมเดลแยกนอกแอป)
ติดตั้ง อัปเดต หรือลบโมเดลได้แบบ 1-Click ใน **ตั้งค่า (`⌘,`) > AI & โมเดล > Speech (ASR)** หรือรันสคริปต์ด้านล่าง:

```bash
./scripts/setup-openthai-asr.sh      # OpenThai 2.0 Streaming (ไทยล้วน + แยกผู้พูด, ~650 MB)
./scripts/setup-local-whisper.sh     # Local Whisper Multilingual (ไทย+อังกฤษ ออฟไลน์, ~550 MB)
./scripts/run-openthai-asr.sh        # รันเซิร์ฟเวอร์เอง (ปกติ Wipa เปิด/ปิดให้อัตโนมัติ)
```

> ข้อมูลผู้ใช้ API Key ไฟล์เสียง และไฟล์โมเดลทั้งหมดเก็บแยกนอกโปรเจกต์ที่ `~/Library/Application Support/Wipa/` เพื่อไม่ให้ไฟล์ขนาดใหญ่หรือความลับติดขึ้น Git

---

## เอกสารประกอบ
- **[คู่มือการใช้งาน macOS ฉบับสมบูรณ์ (ภาษาไทย)](docs/USER_GUIDE_MACOS.th.md)**
- **[Complete macOS User Guide (English)](docs/USER_GUIDE_MACOS.md)**
- [Brand Identity & UI Design Guide (Quiet Luminance)](docs/BRAND_GUIDE.md)
- [สถาปัตยกรรมและแผน Cross-Platform Core / Wasm (Architecture Guide)](docs/ARCHITECTURE.md)
- [Platform Capability Matrix](docs/PLATFORM_MATRIX.md)
- [Product Backlog](docs/BACKLOG.md)
- [Versioning & Release Policy](docs/RELEASE_POLICY.md)
- [macOS Changelog](macos/CHANGELOG.md) · [Android Changelog](android/CHANGELOG.md)

---

## เบื้องหลังสถาปัตยกรรมและกิตติกรรมประกาศ (Built on Open Shoulders)

Wipa เกิดจากความเชื่อว่า **เครื่องมือเสียงที่ดีไม่ควรบังคับให้เราเลือกระหว่างความเร็วแบบ Native, ความเข้าใจภาษาไทย-อังกฤษ หรือความเป็นส่วนตัว** เราจึงไม่ได้สร้างโมเดล AI ทุกตัวขึ้นเองตั้งแต่ศูนย์ แต่เลือกออกแบบ Wipa เป็น **แอป Native Swift ที่ไม่มีไลบรารี Swift ภายนอกเลย (0 external Swift packages)** เพื่อทำหน้าที่เป็นตัวประสานพลังของระบบนิเวศ Open-Source AI ของไทยและระดับโลกเข้าด้วยกัน โดยไฟล์โมเดลทั้งหมดจะถูกดาวน์โหลดแยกไว้นอกแอปที่ `~/Library/Application Support/Wipa/Models/`

เราขอขอบคุณและให้เครดิตเจ้าของโครงการ ชุมชน และผู้พัฒนาทุกทีมที่ทำให้ Wipa เกิดขึ้นได้จริง:

| ชั้นสถาปัตยกรรม | โครงการ / ผู้พัฒนา | บทบาทใน Wipa |
| :--- | :--- | :--- |
| **Native OS** | [Apple macOS Frameworks](https://developer.apple.com/documentation/) (`SwiftUI`, `ScreenCaptureKit`, `AVFoundation`, `Speech`, `Vision`) | ตัวแอป Swift ล้วน, อัดเสียงระบบไร้บอท, ถอดเสียงและ OCR ออฟไลน์บนเครื่อง |
| **Thai Open AI** | [OpenThaiGPT / iApp](https://huggingface.co/iapp) · [ohmeet-com Sherpa-ONNX](https://huggingface.co/ohmeet-com/openthai2.0-asr-streaming-sherpa-onnx-560ms-int8) | ถอดเสียงไทย-อังกฤษแบบสด (`OpenThai 2.0 ASR Streaming`), `OpenThai OCR` และ `OpenThai 2.0 LLM` |
| **Thai Slide OCR** | [Typhoon OCR โดย SCB 10X](https://opentyphoon.ai) (`scb10x/typhoon-ocr`) | อ่านข้อความและตารางบนสไลด์ไทย-อังกฤษอย่างแม่นยำ |
| **Offline Speech & Voiceprint** | [k2-fsa / sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) · [pyannote.audio 3.0](https://github.com/pyannote/pyannote-audio) · [NVIDIA NeMo TitaNet](https://github.com/NVIDIA/NeMo) | เอ็นจิน ONNX ออฟไลน์, แยกช่วงผู้พูด และระบบจดจำลายเสียง (Voiceprint) ข้ามการประชุม |
| **Local Sidecar & Runtimes** | [FastAPI](https://github.com/fastapi/fastapi) · [Uvicorn](https://github.com/encode/uvicorn) · [NumPy](https://numpy.org) · [Hugging Face Hub](https://github.com/huggingface/huggingface_hub) · [Ollama](https://ollama.com) · [llama.cpp](https://github.com/ggml-org/llama.cpp) · [vLLM](https://github.com/vllm-project/vllm) | เซิร์ฟเวอร์ ASR/Diarization ในเครื่อง และรันไทม์สำหรับโมเดลภาษา/OCR ออฟไลน์ |
| **Optional BYO Cloud & CLI** | [Google Gemini API](https://ai.google.dev) · [OpenAI API & Codex CLI](https://openai.com) · [Anthropic Claude Code CLI](https://www.anthropic.com) | ทางเลือกเชื่อมต่อ API หรือ CLI ที่ผู้ใช้มีอยู่แล้ว (ไม่บังคับ และคีย์อยู่ในเครื่องคุณเท่านั้น) |

> **หมายเหตุลิขสิทธิ์:** โค้ดของ Wipa เผยแพร่ภายใต้ [Apache-2.0](LICENSE) ส่วนโมเดล ไลบรารี และ API ของบุคคลที่สามทั้งหมดยังคงเป็นลิขสิทธิ์และอยู่ภายใต้เงื่อนไขของเจ้าของต้นทางแต่ละราย ดูรายการอ้างอิงฉบับเต็มใน [NOTICE](NOTICE)

---

## สัญญาอนุญาต (License)

Copyright © 2026 **BBM Co., Ltd.**  
เผยแพร่ภายใต้สัญญาอนุญาต **[Apache License 2.0](LICENSE)** ดูรายละเอียดเพิ่มเติมใน [NOTICE](NOTICE)
