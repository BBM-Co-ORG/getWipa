# Wipa (วิภา) — Platform Capability Matrix & Roadmap

เอกสารนี้สรุปความสามารถ ข้อจำกัดระดับระบบปฏิบัติการ (OS/Browser) และแนวทางการขยายสถาปัตยกรรมของ **Wipa (วิภา)** ให้รองรับครบทุกแพลตฟอร์ม ทั้ง **Desktop Native**, **Mobile Native**, **Web (Desktop)** และ **Web (Mobile)**

---

## 1. ตารางเปรียบเทียบความสามารถตามแพลตฟอร์ม (Platform Capability Matrix)

| ฟีเจอร์ของ Wipa | macOS Native | Windows Native | iOS Native | Android Native | Web (Desktop Browser) | Web (Mobile Browser / PWA) | รายละเอียดทางเทคนิค |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **OpenThai 2.0 ASR Streaming (WebSocket `/v1/live`)** | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ *(เฉพาะตอนเปิดหน้าจอ)* | Desktop/Native สตรีมเบื้องหลังได้ ส่วน Mobile Web (โดยเฉพาะ iOS Safari) จะหยุดไมค์เมื่อล็อกจอหรือสลับแอป |
| **รันโมเดล ASR Local ออฟไลน์บนเครื่อง (ONNX)** | ✅ | ✅ | ✅ *(ขนาดเล็ก/CoreML)* | ✅ *(ONNX/NNAPI)* | ⚠️ *(WebGPU/WASM ช้ากว่า)* | ❌ *(RAM/แบตไม่พอ)* | macOS/Windows รัน `sherpa-onnx` INT8 (~650 MB) ลื่นมาก ส่วนฝั่ง Web/Mobile แนะนำต่อ ASR Server กลาง |
| **LLM เกลาคำ / สรุปประชุม / Mind Map / Ask Wipa** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | **100% ข้ามแพลตฟอร์ม** แชร์ Prompt + JSON Schema + Backend API เดียวกันทั้งหมด |
| **คำศัพท์ส่วนตัว (My Vocabulary) & Task Board** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ซิงก์ผ่าน Backend กลาง (REST/WebSocket) ใช้ได้ทุกอุปกรณ์ |
| **คีย์ลัดทั่วระบบ (`⌥Space` / `Alt+Space`) + Floating HUD + พิมพ์ลงทุกแอป (Auto-Paste)** | ✅ (`Carbon` + `CGEvent`) | ✅ (`Win32` + `SendInput`) | ⚠️ *(ทำเป็น Custom Keyboard)* | ⚠️ *(ทำเป็น IME Keyboard)* | ❌ *(ต้องคัดลอก/วาง หรือใช้ Browser Extension)* | ❌ | จุดแข็งเฉพาะ Native App; มือถือใช้วิธีสร้างคีย์บอร์ดเสียงแทนคีย์ลัด |
| **อัดประชุมไร้บอท: เสียงคุณ (ไมค์) + เสียงฝั่งในห้อง (System Audio)** | ✅ (`ScreenCaptureKit`) | ✅ (`WASAPI Loopback`) | ❌ *(iOS บล็อก)* | ⚠️ *(หลายแอปประชุมปิด capture)* | ⚠️ *(ดักได้เฉพาะแท็บเบราว์เซอร์ผ่าน `getDisplayMedia`)* | ❌ *(ไม่มี `getDisplayMedia`)* | Desktop Native อัด Zoom/Meet/Teams ได้สมบูรณ์แม้ใส่หูฟัง; Web Desktop อัด Google Meet/Teams บนแท็บ Chrome/Edge ได้ |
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

## 3. แนวทางการขยายสถาปัตยกรรม (Architecture Roadmap)

1. **เฟส 1 (ปัจจุบัน — macOS Native Prototype):**
   - พิสูจน์ UX/UI และเวิร์กโฟลว์หลักบน macOS (Swift + SwiftUI + ScreenCaptureKit + OpenThai 2.0 ASR Streaming + Claude/Codex CLI + Gemini/OpenAI/Ollama)
   - แยกไฟล์โมเดลและข้อมูลผู้ใช้ออกจากโค้ดและตัว `.app` (`~/Library/Application Support/Wipa/`)
2. **เฟส 2 (Shared Backend + Web Portal):**
   - แยกชั้น AI, OpenThai ASR Streaming Server (WebSocket/HTTP), และ Cloud Sync API ไว้เป็น Backend กลาง
   - เปิด **Web App (Desktop + Mobile)** ให้ดูบันทึก/Mind Map/Ask Wipa และเชื่อมต่อ Cloud Integrations (Google, Notion, n8n) ร่วมกับแอป macOS
3. **เฟส 3 (Cross-Platform Desktop & Mobile):**
   - **Desktop (macOS + Windows):** ย้ายไปใช้ **Tauri v2 (Rust + React/TypeScript)** โดยแชร์ UI กับ Web App และเขียน OS Adapter แยกเฉพาะ 2 ส่วน (`Global Hotkey + Auto-Paste` และ `System Audio + Slide Capture`)
   - **Mobile (iOS + Android):** พัฒนา Native/Cross-platform App ที่รองรับ **Background Audio Recording** และ **Custom Voice Keyboard (iOS Extension / Android IME)**
