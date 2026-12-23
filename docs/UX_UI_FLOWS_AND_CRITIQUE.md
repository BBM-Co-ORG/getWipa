# Wipa (วิภา) — User Flows รายหน้าจอ & UX/UI Critique (เทียบของจริงในโค้ด)

> **เอกสารคู่กัน:** [USER_CAPABILITIES_UX_AUDIT.md](USER_CAPABILITIES_UX_AUDIT.md) · [BRAND_GUIDE.md](BRAND_GUIDE.md)  
> **เวอร์ชันอ้างอิง:** `v0.4.0-preview.6` (macOS Native — SwiftUI)  
> **วัตถุประสงค์:** วิเคราะห์ **เส้นทางการใช้งานจริง (User Flows)** และ **จุดแข็ง–จุดอ่อน–จุดเสียดทาน (UX/UI Critique)** ของทุกหน้าจอในโค้ดปัจจุบัน เพื่อให้ทีมออกแบบ UX/UI ใช้เป็นข้อมูลจริงในการ Redesign และเปรียบเทียบ Before / After

---

## ส่วนที่ 1: End-to-End User Flows (6 เส้นทางหลักของผู้ใช้)

### Flow 1: First-Run Onboarding & การตั้งค่าเริ่มต้น
```mermaid
flowchart LR
    A["เปิด Wipa.app ครั้งแรก"] --> B["หน้าหลัก: พิมพ์เสียง (Command)"]
    B --> C{"สิทธิ์ macOS & AI พร้อมไหม?"}
    C -- "ไม่พร้อม" --> D["Banner เตือนสีส้ม + จุดส้มที่ Sidebar ตั้งค่า"]
    D --> E["เปิด ตั้งค่า > สิทธิ์ & คีย์ลัด"]
    E --> F["เปิด 4 สิทธิ์ใน macOS System Settings"]
    F --> G["เปิด ตั้งค่า > ทั่วไป หรือ AI & โมเดล"]
    G --> H["เลือก Quick Mode Preset / ใส่ API Key หรือโหลด Local ASR"]
    H --> I["กดปุ่ม บันทึกการตั้งค่า (Sticky Save Bar)"]
    C -- "พร้อมแล้ว" --> J["เริ่มใช้งานผ่าน Hotkey / Toolbox / Main Window"]
    I --> J
```
- **Friction ปัจจุบัน:** ไม่มี Guided Onboarding Wizard ทีละขั้น (Step 1 → 2 → 3) ผู้ใช้ใหม่ต้องไล่กดตาม Banner เตือนสลับไปมาระหว่าง `สิทธิ์ & คีย์ลัด`, `System Settings` ของ macOS และ `AI & โมเดล` เอง

---

### Flow 2: Quick Dictate & Voice Edit (พิมพ์เสียงข้ามแอป)
```mermaid
flowchart LR
    A["อยู่ในแอปอื่น (LINE / Cursor / Mail)"] --> B{"วิธีเรียกใช้งาน"}
    B -- "กดค้าง Right ⌥ / แตะ 2 ที" --> C["Floating HUD เด้งด้านล่างจอ + Waveform"]
    B -- "กด ⌥D หรือเลือกจาก Toolbox" --> C
    C --> D{"คลุมข้อความเดิมอยู่ไหม?"}
    D -- "คลุมอยู่" --> E["โหมด Voice Edit: พูดคำสั่งแก้/แปล/ย่อ"]
    D -- "ไม่คลุม" --> F["โหมด Dictate: พูดตามธรรมชาติ"]
    E --> G["ปล่อยมือ / กดซ้ำ (หรือ Esc ยกเลิก)"]
    F --> G
    G --> H["ASR ถอดเสียง → เช็ก Snippet / Backtrack / AI Polish (Smart Tone)"]
    H --> I["Auto-Paste ลงเคอร์เซอร์ + คืน Clipboard เดิม"]
    I --> J{"พูดลงท้าย 'ส่งเลย' / 'send it'?"}
    J -- "ใช่" --> K["กด Enter ส่งอัตโนมัติ"]
    J -- "ไม่" --> L["บันทึกเข้า Dictation History + มิเตอร์ค่าใช้จ่าย"]
    K --> L
```
- **จุดเด่น:** ทำงานแบบ Zero-Window Switch (ไม่ต้องสลับมาหน้าต่าง Wipa เลย) และมีระบบคืน Clipboard เดิม
- **Friction ปัจจุบัน:** หากยังไม่ได้เปิดสิทธิ์ `Accessibility` ระบบจะวางไม่ได้ (ต้องไปสลับเปิดและถ้าอัปเดตบิลด์ใหม่ต้องลบ `-` แล้วบวก `+` ใหม่) และถ้าเลือก `Local Ollama` แต่ปิดไว้จะมีข้อความเตือนบน HUD ระยะสั้น

---

### Flow 3: Bot-Free Meeting Lifecycle (ตั้งแต่เริ่มประชุมจนส่งออก)
```mermaid
flowchart TD
    A["เริ่มประชุม (Zoom / Meet / Teams)"] --> B{"จุดเริ่มต้นการอัด"}
    B -- "Auto Meeting Detection" --> C["Toast มุมขวาบน: เริ่มอัด / ปิด / ไม่เตือนแอปนี้"]
    B -- "⌘⇧R / Toolbox / Live Studio" --> D["เริ่มอัด (ไมค์+ในเครื่อง / ในเครื่อง / ไมค์)"]
    C --> D
    D --> E["หน้าต่างหลักย่อหลบ → แสดง Floating Meeting Mini-Bar"]
    E --> F["ระหว่างอัด: Live Caption + ปักหมุด ⌘⇧H + เก็บสไลด์ ⌥S/Auto + Silence Guard"]
    F --> G["กด ■ หยุด (หรือ Auto-Stop เมื่อเงียบเกินกำหนด)"]
    G --> H{"เงื่อนไข Cost-Safety Guard?"}
    H -- "หยุดเองอัตโนมัติ / >2 ชม." --> I["ข้าม Auto-Summarize ให้ผู้ใช้ตัดช่วงเงียบก่อน"]
    H -- "ปกติ" --> J["ประมวลผลในพื้นหลังแบบ Non-Blocking (ASR/Reuse → Diarization → Slide OCR → Summary + Mind Map)"]
    I --> K["หน้า Meeting Library > 5 แท็บ (Summary / Transcript / Slides / Mind Map / Ask Wipa)"]
    J --> K
    K --> L["แก้ชื่อผู้พูด 1 คลิก / ลบช่วงเงียบ / แปล 2 ภาษา / ส่ง Action Items / ส่งออก ⌘⇧E"]
```
- **จุดเด่น:** แยกเฟส "กำลังประชุม" (Mini-Bar) กับ "หลังจบประชุม" (Library + Non-blocking Banner) ได้ดีมาก
- **Friction ปัจจุบัน:** หลังจบประชุมหน้า `Meeting Detail` มีแถบควบคุมซ้อนกันหลายชั้นมาก (ดูรายละเอียดในส่วนที่ 2 ข้อ 4)

---

### Flow 4: Wipa Assistant & Task Board (สั่งงานข้ามแอป + บอร์ดงาน)
```mermaid
flowchart LR
    A["กด ⌥A / แท็บผู้ช่วย ⌘3 / Quick Action Tile"] --> B["พูดหรือพิมพ์คำสั่ง"]
    B --> C["AI วิเคราะห์และวางแผน Actions (11 Tools)"]
    C --> D["แสดงผลใน Pending Approval + Run Log"]
    D --> E{"ผู้ใช้ตรวจสอบ & กดอนุมัติ"}
    E -- "อนุมัติ" --> F["รันจริง (Task Board / Reminders / Calendar / Mail / Shortcut / Webhook / thClaws)"]
    E -- "ไม่อนุมัติ / ข้าม" --> G["เก็บไว้ในประวัติคำสั่ง (Archive)"]
    F --> H["อัปเดต Badge จำนวนงานค้างบน Sidebar"]
```
- **จุดเด่น:** มี Human-in-the-Loop Approval ป้องกัน AI สั่งรันอีเมล/นัดหมาย/Webhook พลาดโดยไม่ตั้งใจ
- **Friction ปัจจุบัน:** เมื่ออยู่ในโหมด Compact Window ผู้ใช้ไม่สามารถดู Archive (Task Board & Run Logs) ได้เต็มที่ ระบบจะขึ้นแถบชวนให้กดขยายหน้าต่างเต็ม

---

### Flow 5: Menu Bar Toolbox (19 เครื่องมือด่วน)
```mermaid
flowchart LR
    A["คลิกไอคอน Wi บน Menu Bar"] --> B["Popover 416px: Dashboard (Pinned + Recent) | Library (6 หมวด) | Search"]
    B --> C["เลือกเครื่องมือ (เช่น Screen OCR / Quick Translate / Mute Mic / Record)"]
    C --> D{"Readiness Check ผ่านไหม?"}
    D -- "ผ่าน" --> E["ปิด Popover & รันเครื่องมือทันที + อัปเดต Live Activity / Recent"]
    D -- "ไม่ผ่าน" --> F["แจ้งสิทธิ์หรือการตั้งค่าที่ขาด พร้อมปุ่มพาไปแก้"]
```

---

### Flow 6: AI Pipeline, Local Models & Cost Control
```mermaid
flowchart LR
    A["เปิด ตั้งค่า (⌘,)"] --> B{"ระดับผู้ใช้"}
    B -- "ผู้ใช้ทั่วไป" --> C["เปิดแถบ Quick Mode → เลือก 1 ใน 5 Preset → กด Save"]
    B -- "Power User" --> D["เข้า AI & โมเดล → เลือกแท็บย่อย: 1.ASR | 2.LLM | 3.OCR | 4.Usage & Cost"]
    D --> E["ตั้งค่า API Key / Local ASR 1-Click Install / Per-Task Routing / Test Connection"]
    E --> F["กด 'บันทึกการตั้งค่า' บน Sticky Save Bar"]
    F --> G["ใช้งานจริง → ระบบมิเตอร์ลง SQLite + แสดงยอดบน Sidebar / Toolbox / รายการ + เตือน 80%/100%"]
```

---

## ส่วนที่ 2: UX/UI Critique รายหน้าจอ (วิเคราะห์จากโค้ดจริง)

### 1. App Shell, Navigation & Multi-Window Architecture
- **ไฟล์อ้างอิง:** `MainWindowView.swift`, `WipaApp.swift`
- **จุดแข็ง (Strengths):**
  - แยกสี Semantic Accent ชัดเจนตาม `BRAND_GUIDE.md` (`Sky` พิมพ์เสียง, `Pink` ประชุม, `Amber` ผู้ช่วย)
  - มีสถานะ Live Listening + Active Provider + ยอดใช้จ่ายเดือนนี้ อยู่ที่ Footer ของ Sidebar มองเห็นทันทีโดยไม่ต้องเข้า Settings
  - รองรับโหมดข้างจอ (`Compact Companion ⌘\`) และแยกหน้าต่าง (`6 Popout Windows`) สำหรับคนที่ใช้หลายจอ
- **จุดอ่อน / จุดเสียดทาน (Weaknesses & Friction):**
  1. **Mental Model ซ้อนทับหลายชั้น (Window Paradigm Overload):** ผู้ใช้มีทางเข้างานซ้ำกันถึง 5 รูปแบบ (`Main Full` vs `Main Compact` vs `6 Popouts` vs `Menu Bar Toolbox` vs `Global Hotkeys`) ทำให้ผู้ใช้ใหม่ไม่แน่ใจว่าควรเปิดหน้าต่างไหนทิ้งไว้
  2. **IA ของ `คลังข้อมูล (Library)` ขัดกับคีย์ลัด:** มีคีย์ลัดระดับบนสุด `⌘4` (ต่อจาก `⌘1` พิมพ์เสียง, `⌘2` ประชุม, `⌘3` ผู้ช่วย, `⌘5` ตั้งค่า) แต่บน Sidebar จริงมีแค่ **4 เมนู** ไม่มีเมนู `คลังข้อมูล` (ถูกซ่อนไปเป็นแท็บที่ 3 ใน `ตั้งค่า`) ทำให้ไม่สอดคล้องกันทั้งในแง่ IA และความคาดหวังจาก `⌘1–⌘5`
  3. **การออกแบบ 2-Mode Segmented Picker ซ้ำทุกหน้า:** ทั้ง `Dictation`, `Meetings`, `Assistant` ใช้รูปแบบ `Command/Live | History/Library` เหมือนกันหมด — ในแง่ความสม่ำเสมอถือว่าดี แต่ทำให้หน้า `พิมพ์เสียง` และ `ผู้ช่วย` มีความซับซ้อนเกินจำเป็นเวลาแค่ต้องการเปิดมาดูประวัติ

---

### 2. Quick Dictate Workspace & Floating HUD
- **ไฟล์อ้างอิง:** `DictationView.swift`, `DictationCommandView.swift`, `DictationHistoryView.swift`, `FloatingHUDView.swift`
- **จุดแข็ง:**
  - `FloatingHUDView` กะทัดรัด (`390×62px`) ทรง Capsule มืดโปร่งแสง ไม่บังพื้นที่พิมพ์งาน มีคลื่นเสียงสด + ปุ่มหยุด + ปุ่มยกเลิก `✕` ชัดเจน
  - `DictationCommandView` ย้ายตัวเลือกย่อย (`Auto-Paste`, `Smart Tone`, `HUD`, `Auto-Submit`) เข้าไปเก็บใน Popover (`ตัวเลือก`) ทำให้หน้าหลักดูสะอาดตา
  - การ์ด `Latest Result` ทำให้ผู้ใช้เห็นผลลัพธ์ล่าสุดทันทีและกดคัดลอก/ไปดูประวัติได้ไว
- **จุดอ่อน / จุดเสียดทาน:**
  1. **หน้าหลักของ Quick Dictate เป็นหน้า "ตั้งค่ารอ" มากกว่าหน้า "ทำงานจริง":** เพราะการพิมพ์เสียงจริงเกิดในแอปอื่นผ่าน `Right ⌥` / `⌥D` แต่ใน Main Window หน้า `พิมพ์เสียง` กลับถูกวางเป็นหน้าแรก (`Default`) ซึ่งพื้นที่ส่วนใหญ่ถูกใช้ไปกับปุ่ม Orb ใหญ่ + คำอธิบายยาวๆ ที่ผู้ใช้เก่าอ่านจบตั้งแต่วันแรกแล้ว
  2. **สถานะ `สไตล์ (Style)` หายไปในโหมด Compact:** ใน `DictationCommandView.swift` ช่อง Picker เลือกสไตล์ถูกซ่อนเมื่อ `isCompact == true` (`if !isCompact`) โดยไม่มีป้ายบอกเลยว่าตอนนี้กำลังใช้สไตล์ไหนอยู่ (เช่น `AI Prompt` หรือ `Formal`)
  3. **คำอธิบายและป้ายสถานะซ้ำซ้อน:** ใน Hero Card มีทั้งป้ายคีย์ลัดด้านขวาบน, คำอธิบายใต้หัวข้อที่มีคีย์ลัดซ้ำอีก, และบรรทัดสรุปด้านล่าง (`Auto-Paste ON • Smart Tone • HUD`) + ปุ่ม `ปรับตัวเลือก` ที่ซ้ำกับปุ่ม `ตัวเลือก` ด้านบนสุดของหน้าเดียวกัน

---

### 3. Live Meeting Capture (Floating Mini-Bar, Live Studio & Auto-Detect Toast)
- **ไฟล์อ้างอิง:** `FloatingMeetingBarView.swift`, `MeetingLiveWorkspaceView.swift`, `MeetingPromptToastView.swift`
- **จุดแข็ง:**
  - **Click-Through Child Drawers:** แยกหน้าต่างลูกสำหรับ Live Caption / Slide Gallery / Preview Toast ให้คลิกทะลุพื้นที่ว่างไปแอปประชุมได้จริง เป็น UX ที่ใส่ใจมาก
  - รองรับทั้งแนวนอนและแนวตั้ง + Snap ซ้าย/กลาง/ขวา
  - `Live Studio` มีปุ่ม **`ตามให้ทัน (Catch Up)`** และ `Rolling Digests` ซึ่งแก้ Pain Point คนเข้าประชุมสายหรือเหม่อได้ตรงจุด
- **จุดอ่อน / จุดเสียดทาน:**
  1. **ความกว้างของ Mini-Bar แนวนอน (`666px`):** ค่อนข้างกว้างมากบนจอโน้ตบุ๊ก 13–14 นิ้ว เสี่ยงบังแถบควบคุมด้านบนของ Zoom/Meet/Browser
  2. **ความหนาแน่นของปุ่มบน Mini-Bar:** มีปุ่มควบคุมรวมกันหลายตัว (เวลา, พัก, ไฮไลต์, ปุ่มสไลด์แบบแบ่ง 3 ส่วน `เก็บ | แกลเลอรี | ▾`, กางคำบรรยาย, สลับแนวตั้ง/แนวนอน, ยกเลิก, หยุด, เปิดหน้าต่างหลัก) ซึ่งผู้ใช้ระหว่างประชุมอาจจำความหมายไอคอนไม่ได้ถ้าไม่มี Hover Tooltip
  3. **Drawer ซ้อนกันหลายชั้น:** หากเปิดทั้ง `Live Caption Expanded` + `Slide Gallery` + มี `Slide Preview Toast` + `Silence Guard` พร้อมกัน พื้นที่ลอยบนจอจะกินพื้นที่สูงมาก

---

### 4. Meeting Library & 5-Tab Detail Workspace (จุดที่มีความหนาแน่นสูงสุด)
- **ไฟล์อ้างอิง:** `MeetingsView.swift`, `MeetingDetailView.swift`, `MeetingTranscriptView.swift`, `MeetingSummaryAndMindMapView.swift`, `MeetingSlidesView.swift`, `MeetingAskWipaView.swift`
- **จุดแข็ง:**
  - **Non-Blocking Background Processing Banner:** ดู/อ่านโน้ตเดิมได้ระหว่างระบบกำลังถอดเสียงหรือสรุป ไม่ล็อกจอ
  - **Audio-Transcript-Slide Sync:** กดเวลา `▶ 00:45` กระโดดเสียงได้ทันที, มีสไลด์ซิงก์ตามเวลาเสียง, มีแถบ Now-Playing พร้อมปุ่ม `ไปที่ท่อนนี้`
  - เครื่องมือจัดการเทประดับโปร (สลับแทร็ก Mix/Mic/System, แปล 3 มุมมอง, ถอดเสียงใหม่เฉพาะช่วงเวลา, เลือกหลายท่อนลบแบบกลุ่ม, 1-Click Speaker Rename)
- **จุดอ่อน / จุดเสียดทาน (สำคัญมาก):**
  1. **Vertical Chrome Stacking (แถบหัวซ้อนกันมากเกินไป):** ใน `MeetingDetailView` + `MeetingTranscriptView` เมื่อกำลังเล่นเสียงพร้อมสไลด์ อาจมีแถบด้านบนซ้อนกันสูงสุดถึง **7–8 ชั้น** ก่อนจะถึงบรรทัดแรกของเนื้อหาจริง (Budget Banner → Live Recording Banner → Meeting Header/Player → Synced Slide Strip → 5-Tab Picker → Processing Banner → Active Slide Banner → Now-Playing Bar → Speaker/Toolbar) ทำให้พื้นที่อ่านจริง (Reading Viewport) เหลือน้อยมาก
  2. **Bug เชิง UX — แสดงสไลด์ซิงก์ซ้ำ 2 รอบบนแท็บ Transcript:**
     - `MeetingDetailView.swift` แสดง `syncedSlideMiniStrip` เมื่อ `isPlayingMeeting && !slides.isEmpty && detailTab != .slides`
     - ขณะเดียวกัน `MeetingTranscriptView.swift` ก็แสดง `activeSlide` banner อีกอันที่ด้านบนสุดของแท็บ `Transcript` ด้วย → ส่งผลให้ตอนกดฟังเสียงในแท็บถอดเทป **มีแถบสไลด์โผล่ซ้อนกัน 2 แถบติดกัน!**
  3. **ความซับซ้อนของเครื่องมือในแท็บ Transcript:** ปุ่มควบคุม (Select Mode, Range Re-transcribe, Translate 3 โหมด, Speaker Chips, Voice Isolation, Audio Track) อัดแน่นอยู่รอบๆ พื้นที่อ่านข้อความ ซึ่งขัดกับหลัก `90% Calm Neutrals` ใน `BRAND_GUIDE.md`

---

### 5. Wipa Assistant & Task Board
- **ไฟล์อ้างอิง:** `AgentWorkspaceView.swift`
- **จุดแข็ง:**
  - มี **4 Quick Action Tiles** ช่วยลดอาการ "Blank Canvas Syndrome" (ผู้ใช้เห็นตัวอย่างทันทีว่าสั่งอะไรได้บ้าง)
  - มี **Pending Approval** ที่โปร่งใสก่อนรันคำสั่งข้ามแอป
  - Task Board ทรงพลังมาก (จัดกลุ่มพับได้ 3 ระดับ, แท็ก, ความสำคัญ, กรอง/เรียงลำดับครบ)
- **จุดอ่อน / จุดเสียดทาน:**
  1. **สองบทบาทที่หนักพอๆ กันถูกยัดในหน้าเดียว:** "AI Command Launcher" (สั่งแล้วจบเร็ว) กับ "Full Task Manager" (จัดการงาน 3 ระดับ + แท็ก + กรอง + ประวัติ Run Logs) มีจังหวะการใช้งานต่างกันมาก แต่ถูกผูกด้วย Segmented Picker เดียวกัน
  2. **ประสบการณ์ Compact Mode สะดุด:** เมื่อสลับไปแท็บ `Archive` ในโหมด Compact ระบบจะแสดงข้อความแนะนำให้ขยายหน้าต่างเต็ม แทนที่จะปรับ Layout เป็นรายการงานแบบ 1 คอลัมน์ที่ใช้งานได้จริง

---

### 6. Wipa Toolbox (Menu Bar Popover)
- **ไฟล์อ้างอิง:** `MenuBarContentView.swift`, `WipaToolboxModels.swift`
- **จุดแข็ง:**
  - ออกแบบสวยงาม เป็นระเบียบ มีทั้ง `แดชบอร์ด` (Pinned Grid 4 คอลัมน์ + Recent) และ `คลังเครื่องมือ` (6 หมวด + ค้นหาสองภาษา)
  - ฟังก์ชันอรรถประโยชน์อย่าง `Screen OCR`, `Quick Translate`, `Mute Mic`, `Keep Awake` ทำให้ Menu Bar มีคุณค่าใช้งานทุกวันแม้ไม่ได้ประชุม
- **จุดอ่อน / จุดเสียดทาน:**
  1. **จำนวนเครื่องมือ 19 ตัวเริ่มเยอะเกิน Popover สูง `420px`:** โดยเฉพาะเมื่อมี `Live Activity` แทรกด้านบน ทำให้ต้องเลื่อน Scroll บ่อย
  2. **ชื่อและจำนวนไม่ตรงกันในเอกสารบางจุด:** คู่มือยังระบุ "18 เครื่องมือ" แต่ในโค้ดจริงมี **19 เครื่องมือ** (เพิ่ม `ช่วยเขียน Prompt / Prompt Enhancer` เข้ามา)
  3. **ขาดตัวบอก Shortcut บนการ์ด Grid บางตัว:** ผู้ใช้ที่เปิด Toolbox บ่อยๆ จะเรียนรู้คีย์ลัดได้เร็วขึ้นมากหากเห็นป้ายคีย์ลัดเล็กๆ กำกับบนเครื่องมือหลัก

---

### 7. Settings, AI Pipeline & Cost Control
- **ไฟล์อ้างอิง:** `SettingsAndDictionaryView.swift`, `SettingsGeneralTab.swift`, `SettingsAIModelsTab.swift`, `SettingsASROCRTab.swift`, `SettingsUsageCostTab.swift`, `SettingsPermissionsIntegrationsDiagnosticsTabs.swift`
- **จุดแข็ง:**
  - มี **5 Quick Mode Presets** ช่วยให้คนไม่อยากตั้งค่าเองเลือกจบในคลิกเดียว
  - มี **Live Pipeline Strip (`1. ASR → 2. LLM → 3. OCR → 4. Usage`)** ทำให้เห็นภาพรวมสถาปัตยกรรม AI ชัดเจนมาก
  - มี **Unified Sticky Save / Revert Bar** พร้อมบอกชื่อหมวดที่มีการแก้ไขค้างอยู่ ป้องกันการลืมกดบันทึกได้ดี
  - ระบบ **Cost Control** ละเอียดและโปร่งใสระดับองค์กร (Budget Cap, Auto-Fallback Local, ยอดประหยัดจาก Local, Pre-flight Estimate)
- **จุดอ่อน / จุดเสียดทาน:**
  1. **UI ซ้ำซ้อนระหว่างแท็บ `ทั่วไป` และ `AI & โมเดล`:**
     - แถบ `collapsiblePresetBar` ปรากฏซ้ำเหมือนกันเป๊ะบนหัวของทั้ง 2 แท็บ
     - การ์ด `ภาพรวมความพร้อมระบบ` (4 ช่อง) ในแท็บ `ทั่วไป` แสดงสถานะ `1. ASR`, `2. LLM`, `3. OCR` ซ้ำกับ `Live Pipeline Strip` ในแท็บ `AI & โมเดล`
  2. **ความลึกของแท็บซ้อน 2 ชั้น (Nested Tabs):** ผู้ใช้ต้องกด `ตั้งค่า (Sidebar)` → `AI & โมเดล (Top Tab 6 แท็บ)` → `ASR / LLM / OCR / Usage (Sub-Tab 4 แท็บ)` และด้านใน LLM ยังมี `Active Engine + Per-Task Routing` + `Provider Credentials` อีก 9–10 ผู้ให้บริการ ทำให้ Cognitive Load สูงมากสำหรับผู้ใช้ใหม่
  3. **การกระจายตัวของการตั้งค่าที่เกี่ยวข้องกัน:** เช่น การตั้งค่า Meeting (`Auto Meeting Detection`, `Silence Guard`, `Max Duration Cap`, `Live Meeting Mode`, `Post-Meeting ASR Reuse`) ถูกนำไปวางไว้ในแท็บ **`สิทธิ์ & คีย์ลัด`** แทนที่จะอยู่ในหมวดประชุมหรือทั่วไป ทำให้ผู้ใช้หาไม่เจอ

---

### 8. Personal Library (`⌘4`) & Quick Guide (`⌘?`)
- **ไฟล์อ้างอิง:** `LibraryView.swift`, `QuickGuideView.swift`
- **จุดอ่อน / จุดเสียดทาน:**
  1. **`LibraryView` ถูกฝังใน Settings:** คำศัพท์ส่วนตัว, Voice Snippets และ Voiceprint Profiles เป็น **User Data ที่ใช้งานและแก้ไขบ่อย** ไม่ใช่ System Settings การซ่อนไว้ใน Settings ทำให้ผู้ใช้ไม่ค่อยเข้ามาดูแลและไม่รู้ว่ามีฟีเจอร์ Snippets/Voiceprints
  2. **`QuickGuideView` ข้อมูลล้าสมัยบางจุด:**
     - ลิงก์ปุ่ม `คู่มือฉบับเต็ม (GitHub)` ชี้ไปที่ `BBM-Co-ORG/wipa-public/blob/main/docs/USER_GUIDE.md` (ลิงก์เก่า แทนที่จะเป็น `BBM-Co-ORG/getWipa/blob/main/docs/USER_GUIDE_MACOS.md`)
     - ยังเขียนว่า *"ครบทั้ง 3 โหมด"* (ยังไม่รวม Wipa Toolbox) และ `⌘4` ยังเขียนว่า *"คำศัพท์"* แทนที่จะเป็น *"คลังข้อมูล"*

---

## ส่วนที่ 3: ตารางจัดลำดับความสำคัญเพื่อออกแบบ UX/UI ใหม่ (UX Priority Matrix)

ใช้ตารางนี้เป็น Checklist หลักในการเทียบดีไซน์ใหม่กับ UI ปัจจุบัน:

| ระดับ | ประเด็นที่ต้องแก้ / ออกแบบใหม่ | เหตุผลและผลกระทบต่อผู้ใช้ | แนวทางออกแบบที่แนะนำ (Target UX) |
| :---: | :--- | :--- | :--- |
| **P0** | **ลด Vertical Chrome Stacking + แก้ Slide Strip ซ้ำ 2 อันใน Meeting Transcript** | กระทบประสบการณ์อ่านและฟังเทปประชุมโดยตรง ทำให้พื้นที่อ่านแคบและสับสน | รวมแถบควบคุมให้เหลือไม่เกิน 2 ชั้น (Header+Player และ Tab+Contextual Toolbar) และลบ `activeSlide` ซ้ำออกจาก `MeetingTranscriptView` ให้ใช้ Strip เดียวร่วมกัน |
| **P0** | **จัด IA ใหม่: แยก `คลังข้อมูล (⌘4)` ออกจาก `ตั้งค่า` และย้ายตั้งค่า Meeting ออกจาก `สิทธิ์ & คีย์ลัด`** | ลดความสับสนในการหาฟีเจอร์สำคัญ (Snippets, Voiceprints, Silence Guard, Live Mode) | ดึง `คลังข้อมูล` ขึ้น Sidebar ระดับเดียวกับ `⌘1–⌘4` (ให้ตรงกับคีย์ลัด `⌘1–⌘5`) และจัดกลุ่ม Settings ใหม่เป็น: `ทั่วไป`, `AI & โมเดล`, `การประชุม & เสียง`, `สิทธิ์ & คีย์ลัด`, `เชื่อมต่อ`, `บันทึกระบบ` |
| **P0** | **First-Run Guided Onboarding (3 ขั้นตอนจบใน 1 นาที)** | ลด Drop-off ของผู้ใช้ใหม่ที่ติดเรื่องสิทธิ์ macOS 4 ตัวและไม่รู้จะเลือก AI Engine ไหน | ทำ Onboarding Modal/Flow ครั้งแรก: (1) ขอสิทธิ์ macOS ทีละปุ่มพร้อมสถานะสีเขียว (2) เลือก 1 ใน 5 Quick Mode Presets (3) ทดลองกด `Right ⌥` พูดคำแรกให้สำเร็จ |
| **P1** | **ตัดความซ้ำซ้อนใน Settings (`ทั่วไป` vs `AI & โมเดล`) และแยกโหมด Simple / Advanced** | ลด Cognitive Load ในหน้าตั้งค่า AI ที่มีตัวเลือกเกือบ 10 ผู้ให้บริการ | แสดง `Quick Mode Presets` และ `Readiness` เป็นหน้าหลักแบบสะอาดในโหมด Simple แล้วซ่อน `Per-Task Routing` / `Credentials` ไว้ในโหมด Advanced หรือ Drawer |
| **P1** | **ปรับ Mini-Bar ขณะอัดประชุมให้กะทัดรัดขึ้น** | ลดการบังหน้าต่าง Zoom/Meet บนจอโน้ตบุ๊ก 13–14 นิ้ว | ลดความกว้างจาก `666px` เหลือ ~`440–480px` โดยยุบปุ่มรองเข้าเมนู `⋯` และควบคุมไม่ให้ Drawer ซ้อนเกิน 1 ตัวพร้อมกัน (เช่น เปิด Slide Gallery แล้วพับ Live Caption อัตโนมัติ) |
| **P1** | **เคลียร์บทบาทระหว่าง `Main Window` vs `Compact` vs `Popout` vs `Toolbox`** | ป้องกันผู้ใช้สับสนว่าควรเริ่มงานจากจุดไหน | กำหนดบทบาทชัด: **Menu Bar / Hotkey** = สั่งงานทันที (Quick Actions), **Main Window** = คลังอ่าน/จัดการ/วิเคราะห์ (Archive & Studio), **Compact/Popout** = โหมดเสริมสำหรับ Power User (ซ่อนไว้เป็นตัวเลือกเสริมไม่แย่งสายตา) |
| **P2** | **เพิ่มตัวบอกสไตล์ใน Compact Dictation + อัปเดต `QuickGuideView`** | แก้จุดบกพร่องเล็กๆ ที่ทำให้เสียความน่าเชื่อถือและผู้ใช้ไม่เห็นสถานะสไตล์ปัจจุบัน | แสดง Badge สไตล์ปัจจุบันใน Compact Dictate และอัปเดตลิงก์ GitHub + เนื้อหา Toolbox/Library ใน `QuickGuideView` ให้ตรงกับเวอร์ชันล่าสุด |
| **P2** | **เตรียม Layout ให้พร้อม Cross-Platform (Windows / Web / Mobile)** | รองรับ Roadmap ใน `PLATFORM_MATRIX.md` โดยไม่ต้องรื้อ UI ใหม่ทั้งหมด | แยก Navigation & Reading Views (Dictate History, Meeting Detail 5 Tabs, Task Board, Library, Usage) ให้เป็น Responsive Core Layout และแยกส่วน macOS-only (Menu Bar, Floating Mini-Bar, Hold-to-Talk) เป็น OS Adapter Layer |
