🌐 [English](README.md) | **ภาษาไทย**

# Wipa (วิภา) — Voice Intelligence for macOS

**Wipa (วิภา)** เป็นแอป Native macOS (Swift + SwiftUI) ที่ออกแบบในสไตล์ **Quiet Luminance & Liquid Glass** รวม 3 เวิร์กโฟลว์ด้านเสียงและผู้ช่วยอัจฉริยะไว้ในแอปเดียว รองรับภาษา **ไทย / English** เต็มรูปแบบทั้งหน้าจอแอปและเมนู macOS

📖 **[อ่านคู่มือการใช้งาน macOS ฉบับสมบูรณ์ (ภาษาไทย)](docs/USER_GUIDE_MACOS.th.md)** · **[Read macOS English User Guide](docs/USER_GUIDE_MACOS.md)**

---

## ความสามารถหลัก (v0.4.0-preview.1)

### 1. พิมพ์เสียงทันที (Quick Dictate — `⌥ ขวา` กดค้าง / `⌥D`)
- **Hold-to-Talk & Hands-Free Lock:** กด `⌥ ขวา` (หรือ `Fn` / `⌘ ขวา` / `⌃ ขวา`) ค้างไว้แล้วพูด ปล่อยมือปุ๊บวางข้อความทันที หรือแตะ 2 ทีเพื่อล็อกโหมดแฮนด์ฟรี และกด `Esc` ยกเลิกได้ตลอดเวลา
- **App-Aware Smart Tone & AI Prompt Mode:** อ่านแอปที่เปิดอยู่ + ชื่อหน้าต่าง + ข้อความรอบเคอร์เซอร์เพื่อปรับโทนอัตโนมัติ (แชท LINE/Slack, อีเมล Mail/Docs, โค้ด VS Code/Terminal และจัดโครงสร้าง Prompt สำหรับแชท AI และ AI Agent)
- **Voice Edit Selection:** คลุมข้อความเดิมในแอปไหนก็ได้แล้วพูดคำสั่งแก้ (เช่น แปลภาษา, ปรับให้สุภาพ, สรุปสั้นลง) -> วางทับให้ตรงนั้นทันที
- **Fast Polish Mode (`เร็วสุด ⚡`) + Backtrack ไทย-อังกฤษ:** ตัดคำฟุ่มเฟือยและท่อนที่พูดเปลี่ยนใจกลางประโยค วางข้อความสั้นใน `< 0.1 วิ` พร้อม **คืนค่า Clipboard เดิม** หลัง Auto-Paste และมีเสียงสัญญาณเบาๆ (Earcon)
- **Voice Snippets & Voice Auto-Submit:** พูดคีย์เวิร์ดเพื่อแทรกข้อความหลายบรรทัดพร้อมตัวแปร `{{date}}`, `{{time}}`, `{{weekday}}` และพูด *"ส่งเลย"* / *"send it"* ท้ายประโยคเพื่อกด Enter ส่งเข้าแชทอัตโนมัติ

### 2. บันทึก & สรุปการประชุมไร้บอท (Voice Notes & Meetings — `⌘⇧R`)
- **อัดเสียงไร้บอท 3 โหมด:** `ไมค์+ในเครื่อง`, `ในเครื่อง` (System Audio ผ่าน `ScreenCaptureKit`), และ `ไมค์` (ใช้ได้แม้ใส่หูฟัง)
- **Floating Meeting Mini-Bar:** ย่อหน้าต่างใหญ่หลบอัตโนมัติเหลือแถบลอย Liquid Glass พร้อมปุ่มย่อ/ขยาย Toggle, พัก/ต่อ, ไฮไลต์ (`⌘⇧H`), ยกเลิกพร้อมยืนยัน และหยุดสรุป
- **เก็บสไลด์ 3 โหมด (`⌥S`) + Slide OCR:** เลือกเก็บ **ทั้งหน้าจอ (ซ่อน Wipa)**, **เฉพาะหน้าต่างที่เลือก**, หรือ **ลากครอบกรอบสไลด์** พร้อมพรีวิวภาพจริงเด้งยืนยันทันที และอ่านข้อความบนสไลด์ด้วย **OpenThai OCR / Typhoon OCR** หรือ **Apple Vision On-Device** ส่งเข้าสรุป ค้นหา และ `Ask Wipa`
- **Local Speaker Diarization + Speaker Rename + Click-to-Seek:** แยกผู้พูดจากโทนเสียงจริงออฟไลน์ (Pyannote 3.0 + TitaNet), คลิกเปลี่ยนชื่อผู้พูดครั้งเดียวอัปเดตทั้งเทปและสรุป, คลิกปุ่มเวลาเพื่อกระโดดไฟล์เสียงไปฟังทันที
- **ส่งออก 1 คลิก (`⌘⇧E`):** คัดลอกสำหรับ LINE/Slack, ส่งออก Markdown พร้อมรูปสไลด์ลง `~/Documents/WipaNotes`, และสร้างร่างอีเมล Follow-up ใน Apple Mail

### 3. ผู้ช่วยวิภา (Wipa Assistant — `⌥A`)
- สั่งงานด้วยเสียงหรือข้อความให้สร้างรายการงาน, เพิ่ม **Apple Reminders**, สร้างนัดใน **Apple Calendar**, ร่างอีเมลใน **Apple Mail**, บันทึกโน้ต Markdown, รัน **macOS Shortcuts** และส่ง **Webhook** (n8n / Make / Backend)

---

## เครื่องยนต์เสียงและ AI ที่รองรับ
- **ถอดเสียง & แยกผู้พูด (ASR + Diarization):** OpenThai 2.0 ASR Streaming (WebSocket `/v1/live` + Pyannote/TitaNet Diarization `/v1/transcribe_diarized`), Apple Speech On-Device (รองรับไฟล์ยาวอัตโนมัติ), Gemini Multimodal, OpenAI Whisper
- **อ่านข้อความบนสไลด์ (Slide OCR):** OpenThai OCR (`iapp/openthai2.0-ocr-markdown`, `2.1`), Typhoon OCR (`scb10x/typhoon-ocr-7b`, `1.5-2b`) ผ่าน Ollama / llama.cpp / vLLM และ Apple Vision On-Device ออฟไลน์
- **ประมวลผล/เกลาคำ/สรุป (LLM):** Claude Code CLI (`claude -p`), Codex CLI (`codex exec`), OpenThai 2.0 (Ollama / vLLM), Google Gemini API, OpenAI API และโหมด On-Device ออฟไลน์

---

## ดาวน์โหลดเวอร์ชัน Preview

| แพลตฟอร์ม | สถานะ | ดาวน์โหลด |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon, macOS 14+) | **เปิดให้ทดลองแล้ว (`v0.4.0-preview.1`)** | [GitHub Releases](https://github.com/BBM-Co-ORG/getWipa/releases) |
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

### ติดตั้งและรัน OpenThai 2.0 ASR + Local Speaker Diarization (เก็บโมเดลแยกนอกแอป)

```bash
./scripts/setup-openthai-asr.sh
./scripts/run-openthai-asr.sh
```

> ข้อมูลผู้ใช้ API Key ไฟล์เสียง และไฟล์โมเดลทั้งหมดเก็บแยกนอกโปรเจกต์ที่ `~/Library/Application Support/Wipa/` เพื่อไม่ให้ไฟล์ขนาดใหญ่หรือความลับติดขึ้น Git

---

## เอกสารประกอบ
- **[คู่มือการใช้งาน macOS ฉบับสมบูรณ์ (ภาษาไทย)](docs/USER_GUIDE_MACOS.th.md)**
- **[Complete macOS User Guide (English)](docs/USER_GUIDE_MACOS.md)**
- [Brand Identity & UI Design Guide (Quiet Luminance)](docs/BRAND_GUIDE.md)
- [Platform Capability Matrix](docs/PLATFORM_MATRIX.md)
- [Product Backlog](docs/BACKLOG.md)
- [Versioning & Release Policy](docs/RELEASE_POLICY.md)
- [macOS Changelog](macos/CHANGELOG.md) · [Android Changelog](android/CHANGELOG.md)

---

## สัญญาอนุญาต (License)

Copyright © 2026 **BBM Co., Ltd.**  
เผยแพร่ภายใต้สัญญาอนุญาต **[Apache License 2.0](LICENSE)** ดูรายละเอียดเพิ่มเติมใน [NOTICE](NOTICE)
