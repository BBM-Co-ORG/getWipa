# Wipa (วิภา) — Platform Capability Matrix & Roadmap

เอกสารนี้สรุปความสามารถ ข้อจำกัดระดับระบบปฏิบัติการ (OS/Browser) และแนวทางการขยายสถาปัตยกรรมของ **Wipa (วิภา)** ให้รองรับครบทุกแพลตฟอร์ม ทั้ง **Desktop Native**, **Mobile Native**, **Web (Desktop)** และ **Web (Mobile)**

---

## 1. ตารางเปรียบเทียบความสามารถตามแพลตฟอร์ม (Platform Capability Matrix)

| ฟีเจอร์ของ Wipa | macOS Native | Windows Native | iOS Native | Android Native | Web (Desktop Browser) | Web (Mobile Browser / PWA) | รายละเอียดทางเทคนิค |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **OpenThai 2.0 ASR Streaming (WebSocket `/v1/live`)** | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ *(เฉพาะตอนเปิดหน้าจอ)* | Desktop/Native สตรีมเบื้องหลังได้ ส่วน Mobile Web (โดยเฉพาะ iOS Safari) จะหยุดไมค์เมื่อล็อกจอหรือสลับแอป |
| **รันโมเดล ASR Local ออฟไลน์บนเครื่อง (ONNX)** | ✅ | ✅ | ✅ *(ขนาดเล็ก/CoreML)* | ✅ *(ONNX/NNAPI)* | ⚠️ *(WebGPU/WASM ช้ากว่า)* | ❌ *(RAM/แบตไม่พอ)* | macOS/Windows รัน `sherpa-onnx` INT8 ทั้ง **OpenThai 2.0 Streaming (~650 MB)** สำหรับไทยล้วน และ **Local Whisper Multilingual (~550 MB)** สำหรับไทย+อังกฤษ พร้อมปุ่ม 1-Click Install/Update/Delete ใน Settings |
| **LLM เกลาคำ / สรุปประชุม / Mind Map / Ask Wipa** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | **100% ข้ามแพลตฟอร์ม** แชร์ Prompt + JSON Schema + Shared Core เดียวกันทั้งหมด |
| **ติดตามการใช้งาน & ค่าใช้จ่าย AI (Usage & Cost Metering)** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | แชร์ `usage-event.schema.json` + `pricing.json` เดียวกันทุกแพลตฟอร์ม ครอบคลุม API Metered, Local Free (+ ยอดประหยัด), และ CLI Plan |
| **คำศัพท์ส่วนตัว (My Vocabulary) & Task Board** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ซิงก์ผ่าน Backend กลาง (REST/WebSocket) ใช้ได้ทุกอุปกรณ์ |
| **คีย์ลัดทั่วระบบ (`⌥Space` / `Alt+Space`) + Floating HUD + พิมพ์ลงทุกแอป (Auto-Paste)** | ✅ (`Carbon` + `CGEvent`) | ✅ (`Win32` + `SendInput`) | ⚠️ *(ทำเป็น Custom Keyboard)* | ⚠️ *(ทำเป็น IME Keyboard)* | ❌ *(ต้องคัดลอก/วาง หรือใช้ Browser Extension)* | ❌ | จุดแข็งเฉพาะ Native App; มือถือใช้วิธีสร้างคีย์บอร์ดเสียงแทนคีย์ลัด |
| **อัดประชุมไร้บอท: เสียงคุณ (ไมค์) + เสียงฝั่งในห้อง (System Audio)** | ✅ (`ScreenCaptureKit`) | ✅ (`WASAPI Loopback`) | ❌ *(iOS บล็อก)* | ⚠️ *(หลายแอปประชุมปิด capture)* | ⚠️ *(ดักได้เฉพาะแท็บเบราว์เซอร์ผ่าน `getDisplayMedia`)* | ❌ *(ไม่มี `getDisplayMedia`)* | Desktop Native อัด Zoom/Meet/Teams ได้สมบูรณ์แม้ใส่หูฟัง; Web Desktop อัด Google Meet/Teams บนแท็บ Chrome/Edge ได้ |
| **ซับแปลวิดีโอ & ประชุมสด 2 ภาษา (Live Dual-Language Subtitles)** | ✅ (`ScreenCaptureKit` + `Apple Speech Stream` / `Whisper` + `Apple Translation` / `Wipa AI`) | ⚠️ *(แผนพัฒนา)* | ❌ *(iOS บล็อกดักเสียงแอปอื่น)* | ⚠️ *(แผนพัฒนา)* | ⚠️ *(เฉพาะแท็บเบราว์เซอร์)* | ❌ | macOS รองรับทั้งแถบซับลอยสำหรับวิดีโอและใน Live Meeting (~1 วิ ด้วย Apple Streaming + Apple On-Device Translation ฟรีออฟไลน์) พร้อมแถบวัดเวลา 3 ช่วง |
| **เก็บภาพสไลด์ระหว่างประชุม (Slide Capture)** | ✅ (`SCScreenshotManager`) | ✅ (`Windows Graphics Capture`) | ❌ *(OS บล็อกแคปแอปอื่น)* | ⚠️ *(ต้องขอ MediaProjection)* | ⚠️ *(จับเฟรมจากแท็บที่แชร์ผ่าน `getDisplayMedia`)* | ❌ | Desktop Native แคปสไลด์สะอาดโดยซ่อนหน้าต่าง Wipa อัตโนมัติ |
| **อัดเสียงห้องประชุมจริง (In-person Mic) & อัปโหลดไฟล์เสียง** | ✅ | ✅ | ✅ *(รองรับ Background Audio)* | ✅ *(Foreground Service)* | ✅ | ⚠️ *(อัปโหลดได้ / อัดสดต้องเปิดจอค้างไว้)* | Native Mobile อัดเสียงขณะล็อกหน้าจอได้ แต่ Mobile Web มักถูก OS ตัดไมค์เมื่อพับจอ |
| **Local CLI Backends (`Claude Code CLI` / `Codex CLI`)** | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ใช้ได้เฉพาะเครื่อง Desktop ที่ติดตั้ง CLI ไว้ (เหมาะสำหรับ Personal Use) |
| **ผู้ช่วยเชื่อมต่อ OS แอปท้องถิ่น (Apple Reminders / Calendar / Mail / Shortcuts)** | ✅ *(Mac-only)* | ⚠️ *(เปลี่ยนเป็น PowerShell / COM)* | ⚠️ *(EventKit / Shortcuts)* | ⚠️ *(Intents)* | ❌ | ❌ | ผูกกับ OS โดยตรง |
| **ผู้ช่วยเชื่อมต่อ Cloud & Automation (Google Calendar, Gmail, Outlook, Notion, Slack, Webhook/n8n)** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | **แนะนำเป็นแกนหลักสำหรับ Cross-Platform** ใช้งานเหมือนกัน 100% ทุกอุปกรณ์ |

---

## 2. สรุปความต่างสำคัญ: Web (Desktop) vs Web (Mobile)

### Web (Desktop Browser — Chrome / Edge / Arc / Safari macOS)
- **ทำได้ดีกว่าที่คิด:** สามารถใช้ `navigator.mediaDevices.getDisplayMedia({ audio: true, video: true })` เพื่อ **อัดเสียงการประชุมบนแท็บเบราว์เซอร์** (เช่น Google Meet, Zoom Web, Teams Web) ควบคู่กับไมโครโฟน (`getUserMedia`) และดึงภาพเฟรมสไลด์จากแท็บนั้นได้โดยไม่ต้องมีบอทเข้าห้อง
- **ข้อจำกัด:** ไม่สามารถดักคีย์ลัดระดับ OS (`⌥Space`) หรือสั่ง Auto-Paste (`⌘V`/`Ctrl+V`) ลงแอปนอกเบราว์เซอร์ได้ (ต้องใช้ปุ่มคัดลอก หรือทำ Chrome Extension เสริมสำหรับเว็บแอป)

### Web (Mobile Browser — iOS Safari / Android Chrome / PWA)
- **ข้อจำกัดสำคัญ:**
  - ไม่มี `getDisplayMedia` → ไม่สามารถดักเสียงระบบหรือเก็บภาพสไลด์จากแอปประชุมอื่นได้
  - ไม่รองรับการอัดเสียงเบื้องหลังเมื่อล็อกหน้าจอหรือสลับแอป (iOS Safari จะหยุด AudioContext / ไมโครโฟนทันที)
  - ไม่สามารถทำเป็นคีย์บอร์ดพิมพ์ด้วยเสียงข้ามแอปได้
- **บทบาทที่เหมาะสมที่สุด:** ใช้เป็น **Companion Portal** สำหรับเปิดดูสรุปการประชุม, Mind Map, ถาม-ตอบ Ask Wipa, อัปโหลดไฟล์เสียงที่อัดไว้, จัดการรายการงาน/คำศัพท์ และสั่งงานผู้ช่วยผ่าน Cloud API

---

## 3. แนวทางการขยายสถาปัตยกรรม (Architecture Roadmap — อ้างอิง `docs/ARCHITECTURE.md`)

1. **เฟส 1 (เสร็จแล้ว — Shared Contracts + macOS Metering Wrapper & Guardrails):**
   - จัดทำ Single Source of Truth ใน `shared/` (`wipa-models.schema.json`, `usage-event.schema.json`, `pricing/pricing.json`, `prompts/prompts.json`)
   - วาง Metering Wrapper (`AIUsageTracker` + `@TaskLocal AIUsageContext`) ครอบทุกการเรียก AI/ASR/OCR/CLI บน macOS พร้อมหน้า Usage & Cost Dashboard
   - ล็อกขอบเขตสถาปัตยกรรมทุกแพลตฟอร์มด้วย `AGENTS.md`, `docs/ARCHITECTURE.md`, และ `scripts/check-architecture.py`
2. **เฟส 2 (เสร็จแล้ว — Shared Core ด้วย Rust → Native FFI + Web Wasm):**
   - สร้าง `shared/core` (Rust) รวม Pricing/Usage Ledger, Dictation/Backtrack/Snippets, `dHash` Slide Dedup และ Export ไว้ที่เดียว
   - คอมไพล์ออกเป็น **Native Library (`wipa-core-ffi` + `wipa_core.h`)** สำหรับ macOS / Windows / iOS / Android และ **WebAssembly (`wipa-core-wasm`, 336 KB)** สำหรับ Web App (Desktop + Mobile)
3. **เฟส 3 (เสร็จแล้ว — Sandboxed Wasm Plugin Runtime):**
   - เปิด **Wasm Plugin Runtime** (`wipa-plugin-host` ด้วย `wasmi` พร้อม Fuel Metering, Memory Cap และ Zero Host Imports) + Canonical `plugin-manifest.schema.json` + ตัวอย่างปลั๊กอิน `.wasm` (`thai-meeting-formatter`, 60 KB) + หน้าจัดการและทดลองรันบน macOS (`Settings → เชื่อมต่อ → Wasm Plugins`)
   - พร้อมต่อยอดขยาย UI & OS Adapter ไป **Windows**, **iOS**, **Android**, และ **Web** โดยแชร์ Core Logic 100% จาก `shared/core`
