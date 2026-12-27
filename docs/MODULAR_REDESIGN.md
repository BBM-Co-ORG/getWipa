# Wipa Modular Redesign & Cross-Platform Refactor Blueprint

เอกสารนี้เป็นพิมพ์เขียวสำหรับปรับสถาปัตยกรรมของ **Wipa • วิภา** ให้แต่ละฟีเจอร์ทำงานแยกจากกันเป็นอิสระ แยกส่วน **การสั่งงาน (Command/Live)** ออกจาก **การจัดการประวัติ (History/Archive)** ภายในแต่ละฟีเจอร์ และแยก **Platform-Agnostic Logic** ออกจาก **Hardware/OS Adapters** เพื่อรองรับการขยายไป **Windows** และ **Web** โดยไม่ละเมิด Hard Rules ใน [`ARCHITECTURE.md`](ARCHITECTURE.md) และ `AGENTS.md`

---

## 1. เป้าหมายหลัก (Goals & Design Principles)

1. **Vertical Feature Isolation (แยกฟีเจอร์อิสระต่อกัน):**
   - `Dictation`, `Meetings`, และ `Assistant` ต้องไม่ใช้ `isBusy`, `errorMessage`, หรือ State กลางร่วมกัน
   - งานที่รันอยู่ในฟีเจอร์หนึ่ง (เช่น สรุปประชุมหรือถอดเทปใหม่) ต้องไม่ไปบล็อกหรือทำให้หน้าจอของอีกฟีเจอร์ค้าง/รีเฟรชโดยไม่จำเป็น
2. **Horizontal Command vs. History Separation (แยกสั่งงานกับจัดการประวัติ — CQRS):**
   - **ฝั่งสั่งงาน (Command / Live Runner):** คุมการรับเสียง คำสั่งสด การประมวลผลปัจจุบัน และเขียนผลลัพธ์ลง Store แบบทางเดียว
   - **ฝั่งจัดการประวัติ (History / Archive):** ค้นหา กรอง อ่าน เล่นเสียงย้อนหลัง แก้ไข ส่งออก ลบ และสั่งงาน Post-processing (เช่น สรุปใหม่/ถอดเทปใหม่/รันซ้ำ) โดยไม่ผูกกับสถานะ Live Session
3. **Safe Hardware Contention Control (คุมทรัพยากรที่แชร์ไม่ได้):**
   - ทรัพยากรระดับฮาร์ดแวร์ที่ชนกันได้ (Microphone, System Audio, Screen Capture, Global Hotkey, Local ASR Stream) ต้องผ่าน **Resource Arbiter** เดียวกันแบบมี Lease และ Conflict Policy ชัดเจน
4. **Cross-Platform Readiness (เตรียมพร้อมสำหรับ Windows & Web):**
   - เริ่มจาก **Pure Refactor Phase** (ไม่เปลี่ยนพฤติกรรม/UI เดิม) เพื่อแยก Business Logic ออกจาก OS APIs ผ่าน **Ports & Adapters**
5. **Preserve Wipa Hard Rules:**
   - ทุกการเรียก AI/ASR/OCR ยังคงต้องผ่าน `AIService` / `SlideOCRService` / `Services/Providers/` และ Meter ผ่าน `AIUsageTracker.shared` + `@TaskLocal AIUsageContext.current`
   - ข้อความ UI ฝั่ง macOS ยังคงต้องเป็นสองภาษาผ่าน `L10n.t(...)` และทุก Destructive Action ต้องมีการยืนยันก่อนลบ

---

## 2. จุดผูกมัดในโค้ดปัจจุบัน (Current Coupling Diagnosis)

| จุดผูกมัดปัจจุบัน | ผลกระทบ | เป้าหมายหลัง Redesign |
| :--- | :--- | :--- |
| `WipaCoordinator.shared` (~2,350 บรรทัด) | รวม Dictation + Meetings + Assistant ไว้ในคลาสเดียว ใช้ `isBusy` และ `errorMessage` ร่วมกัน | แตกเป็น `DictationRunner`, `MeetingCaptureRunner`, `MeetingPostProcessRunner`, `AssistantRunner` |
| `WipaStore.shared` (`ObservableObject` เดียว) | อัปเดต `hudLevel` หรือ `meetings` แล้ว trigger redraw ข้ามไปทุก View | แตกเป็น Feature Stores อิสระ (`SettingsStore`, `LibraryStore`, `DictationHistoryStore`, `MeetingHistoryStore`, `AssistantHistoryStore`) |
| UI ผูก Command กับ History ไว้หน้าเดียวกัน | `MeetingsView` ต้องใช้ `showPastMeetingDuringLive` คอยสลับหน้า, `DictationView` และ `AgentWorkspaceView` ผูกปุ่มสั่งงานไว้กับลิสต์ประวัติ | แยก `*CommandView` (สั่งงาน) และ `*HistoryView` (ประวัติ) ชัดเจน + รองรับ Pop-out เฉพาะฝั่ง Command บน Desktop |
| เรียก `AudioRecorderService.shared` / `OpenThaiStreamingService.shared` ตรงๆ | เสี่ยงแย่งไมโครโฟนหรือทับสถานะ stream กันเองข้ามฟีเจอร์ | คุมผ่าน `AudioSessionArbiter` + Hardware Ports |

---

## 3. สถาปัตยกรรมเป้าหมาย (3-Layer + Vertical Slices)

### 3.1 ระดับ Process และ UI (Sweet Spot)
- **Process Model:** ใช้ **Single App Process** + **Isolated Feature Modules/Actors** (ไม่ต้องแยกเป็น 3 OS Processes เพื่อหลีกเลี่ยง IPC, ปัญหาแย่งไมค์/DB ข้าม Process และให้โครงสร้างตรงกับ Web/Mobile) ส่วน Local ASR ยังทำงานเป็น Sidecar Process แยกได้ตามเดิม
- **UI Model:** ใช้ **1 Main App Shell** (Sidebar เลือกฟีเจอร์หลัก + ตัวสลับ `สั่งงาน` / `ประวัติ` ภายในแต่ละฟีเจอร์) และเสริม **Pop-out / Floating Window เฉพาะฝั่ง Command** บน Desktop Native (macOS/Windows)

### 3.2 แผนผังสถาปัตยกรรม

```text
┌─────────────────────────────────────────────────────────────────────────┐
│  UI Layer (Thin Views: SwiftUI / WinUI / React)                         │
│  ┌─────────────────────┐ ┌─────────────────────┐ ┌────────────────────┐ │
│  │ Dictation           │ │ Meetings            │ │ Assistant          │ │
│  │ • CommandView / HUD │ │ • LiveStudioView    │ │ • CommandBarView   │ │
│  │ • HistoryView       │ │ • LibraryView       │ │ • Logs & TasksView │ │
│  └──────────┬──────────┘ └──────────┬──────────┘ └─────────┬──────────┘ │
└─────────────┼───────────────────────┼──────────────────────┼────────────┘
              ▼                       ▼                      ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Layer 2: Feature Modules (Platform-Agnostic Orchestration & State)     │
│  ┌─────────────────────┐ ┌─────────────────────┐ ┌────────────────────┐ │
│  │ DictationRunner     │ │ MeetingCaptureRunner│ │ AssistantRunner    │ │
│  │         │ (upsert)  │ │ MeetingPostProcess  │ │         │ (upsert) │ │
│  │         ▼           │ │         │ (upsert)  │ │         ▼          │ │
│  │ DictationHistory    │ │         ▼           │ │ AssistantHistory   │ │
│  │ Store               │ │ MeetingHistoryStore │ │ & TaskStore        │ │
│  └──────────┬──────────┘ └──────────┬──────────┘ └─────────┬──────────┘ │
│             └───────────────────────┼──────────────────────┘            │
│                                     ▼                                   │
│  Shared Platform Services:                                              │
│  • AudioSessionArbiter (Lease & Conflict Policy for Non-Shareable HW)   │
│  • AI/ASR/OCR Gateway (AIService, SlideOCRService, AIUsageTracker)      │
│  • SettingsStore, LibraryStore (Dictionary/Snippets), DomainEventBus    │
└─────────────────────────────────────┬───────────────────────────────────┘
                                      ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Layer 1: Pure Domain Core (`shared/core` Rust → Native FFI + Wasm)     │
│  • Pricing/Usage, Dictation Polish/Backtrack/Snippets, dHash SlideDedup │
│  • Planned: SilenceGuardState, TranscriptRangeHelper, Export/Filter     │
└─────────────────────────────────────┬───────────────────────────────────┘
                                      ▼
┌─────────────────────────────────────────────────────────────────────────┐
│  Layer 3: Platform Hardware Adapters (implementing Ports)               │
│  • macOS: AVAudioEngine, ScreenCaptureKit, Carbon/CGEvent, AppleScript  │
│  • Windows: WASAPI Loopback, Windows Graphics Capture, Win32 SendInput  │
│  • Web: getUserMedia, getDisplayMedia, Clipboard API, IndexedDB         │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 4. การแยก Command vs. History ในแต่ละฟีเจอร์

| ฟีเจอร์ | Command Side (ฝั่งสั่งงาน / Live) | History Side (ฝั่งจัดการประวัติ / Archive) | การสื่อสารระหว่าง 2 ฝั่ง |
| :--- | :--- | :--- | :--- |
| **Dictation** | `DictationRunner` + `DictationCommandView` / `FloatingHUDView`<br>• คุม Mic/Stream, ปรับความเร็ว/สไตล์/ภาษา, Auto-Paste | `DictationHistoryStore` + `DictationHistoryView`<br>• ค้นหา, ดู Raw vs Polished, คัดลอก, ส่งออก, ลบ | Runner เขียนผลลัพธ์ผ่าน `historyStore.append(entry)` ทางเดียว |
| **Meetings** | `MeetingCaptureRunner` + `MeetingLiveStudioView` / `FloatingMeetingBar`<br>• อัด Mic/System, แคปสไลด์, Live Transcript, Live Digest, Live Ask, Import | `MeetingHistoryStore` + `MeetingPostProcessRunner` + `MeetingLibraryView`<br>• รายการบันทึก, ค้นหา, เล่นเสียงย้อนหลัง, อ่านสรุป/Mind Map/Ask Wipa<br>• คิว Post-processing แยกต่อ `meetingID` (สรุปใหม่/แปล/ถอดเทปใหม่) | CaptureRunner บันทึกผ่าน `historyStore.upsert(meeting)`<br>PostProcessRunner รันคิวอิสระไม่ยุ่งกับ Live Studio |
| **Assistant** | `AssistantRunner` + `AssistantCommandView` (Quick Bar / Voice)<br>• รับคำสั่งเสียง/ข้อความ, Plan & Approve Actions | `AssistantHistoryStore` + `TaskStore` + `AssistantArchiveView`<br>• ประวัติคำสั่ง (`AgentRunLog`), ค้นหา/กรอง/รันซ้ำ/ลบ, Task Board | Runner บันทึก `AgentRunLog` ลง Store<br>การส่ง Action Item จาก Meeting → Task ผ่าน `DomainEvent` / Intent |

---

## 5. การจัดการทรัพยากรที่แชร์ไม่ได้ (`AudioSessionArbiter`)

### 5.1 ทรัพยากรที่ต้องคุมสิทธิ์
1. **`microphone`**: ไมโครโฟนหลัก (Dictation, Meeting Mic, Assistant Voice)
2. **`systemAudio`**: ดักเสียงระบบ (Meeting System/Mix Capture)
3. **`screenCapture`**: แคปหน้าจอ/สไลด์ (Auto/Manual Slide Capture)
4. **`localASRStream`**: WebSocket/Local Sidecar Stream (กรณีโมเดลรับทีละ 1 session)

> **ข้อบังคับ:** การเล่นเสียงย้อนหลังในหน้า **History (Playback)** ต้องแยกออกจาก **Capture** และไม่ต้องขอ `microphone` lease เพื่อให้เปิดฟังเทปเก่าได้อิสระ

### 5.2 Lease API (ต้นแบบ Interface)
```swift
enum HardwareResource: Hashable {
    case microphone
    case systemAudio
    case screenCapture
    case localASRStream
}

enum FeatureOwner: String {
    case dictation
    case meetingCapture
    case assistantVoice
}

struct ResourceLease: Identifiable {
    let id: UUID
    let resources: Set<HardwareResource>
    let owner: FeatureOwner
    let acquiredAt: Date
}
```

### 5.3 Conflict Policy Matrix (Phase แรก: Exclusive Lease)

| เจ้าของสิทธิ์ปัจจุบัน | คำขอใหม่ที่เข้ามา | พฤติกรรมที่กำหนด (Deterministic Policy) |
| :--- | :--- | :--- |
| ไม่มี (Idle) | ฟีเจอร์ใดก็ได้ | อนุมัติ Lease ทันที |
| `meetingCapture` (Long-running) | `dictation` หรือ `assistantVoice` | **ปฏิเสธอย่างปลอดภัย (Reject with Notice)** ไม่ตัดอัดประชุมกลางคัน พร้อมแจ้งผู้ใช้ให้เลือก: (1) พิมพ์คำสั่งแทน หรือ (2) พักการอัดประชุมชั่วคราว |
| `dictation` (Short-lived) | `meetingCapture` | **Preempt / Finalize** จบหรือยกเลิก Dictation ก่อน แล้วโอนสิทธิ์ให้ Meeting |
| `dictation` | `assistantVoice` (และกลับกัน) | ยกเลิก session สั้นเดิม (หรือรอจบ) แล้วเริ่มอันใหม่ |
| ฟีเจอร์ใดก็ได้ที่ใช้ไมค์ | งานที่ไม่ใช้ไมค์ (History Search, Re-summarize, Assistant Text, Playback) | **อนุญาตให้ทำพร้อมกันได้ 100%** (ไม่ต้องขอ Lease) |

*(หมายเหตุ: ในอนาคตเฉพาะ Desktop Native สามารถอัปเกรดไส้ในของ Arbiter เป็น Audio Tap / Fan-out ได้โดยไม่ต้องแก้โค้ดฝั่ง Feature Runner)*

---

## 6. Hardware Ports Contract (เพื่อรองรับ macOS / Windows / Web)

Feature Runners และ Stores ต้องเรียกผ่าน **Ports (Protocol/Interface)** เท่านั้น ไม่ผูกติดกับ OS API โดยตรง:

| Port Interface | หน้าที่ | macOS Adapter | Windows Adapter | Web Adapter |
| :--- | :--- | :--- | :--- | :--- |
| `AudioCapturePort` | อัดไมค์, ส่ง waveform level, คืนไฟล์/PCM | `AVAudioEngine` / `AudioRecorderService` | `WASAPI` | `getUserMedia` + `AudioWorklet` |
| `SystemAudioCapturePort` | อัดเสียงระบบ + แยก track | `ScreenCaptureKit` | `WASAPI Loopback` | `getDisplayMedia` (Desktop Tab) / Unsupported (Mobile) |
| `SlideCapturePort` | แคปเฟรมสไลด์จากหน้าต่าง/แท็บ | `SCScreenshotManager` | `Windows Graphics Capture` | `getDisplayMedia` video frame / Unsupported (Mobile) |
| `TextInjectionPort` | พิมพ์/วางข้อความลงแอปเป้าหมาย | `CGEvent` + `NSPasteboard` | `Win32 SendInput` + Clipboard | Clipboard Copy (หรือ Extension) |
| `HotkeyPort` | คีย์ลัดทั่วระบบ / Hold-to-Talk | `Carbon` + `NSEvent` | `RegisterHotKey` / Low-level Hook | In-app Keyboard Shortcuts |
| `StoragePort` | อ่าน/เขียน JSON, SQLite, ไฟล์เสียง/สไลด์ | `FileManager` + SQLite3 WAL | Win32 AppData + SQLite3 | `IndexedDB` / OPFS / Cloud Sync |
| `LocalActionPort` | สั่งงานแอปในเครื่อง (Reminders/Mail/Calendar) | `AppleScript` / `EventKit` / Shortcuts | PowerShell / COM / Cloud API | Cloud Integrations เท่านั้น |

---

## 7. แผนการ Refactor เป็นระยะ (Phased Migration Plan)

> **กฎเหล็กของ Phase 0–1:** เป็น **Pure Refactor (Behavior-Preserving)** — ไม่เปลี่ยนหน้าตา UI และไม่แทรกฟีเจอร์ใหม่ใน PR เดียวกัน เพื่อลดความเสี่ยงและตรวจเช็กได้ด้วย Unit Tests เดิมทั้งหมด

### Phase 0 — Pure Refactor: Resource Arbiter, Ports & Feature Stores *(Done — `#1`, `#2`, `#3`)*
- [x] สร้าง `AudioSessionArbiter` พร้อม Unit Tests ครอบคลุม Conflict Policy ทุกกรณี (`#1`)
- [x] นิยาม Hardware Ports (`AudioCapturePort`, `AudioPlaybackPort`, `SystemAudioCapturePort`, `SlideCapturePort`, `TextInjectionPort`, `HotkeyPort`, `LocalActionPort`) และ wrap macOS Services เดิมให้ conform (`#2`)
- [x] แตก `WipaStore` ออกเป็น (`#3`):
  - `SettingsStore` (ตั้งค่า, ภาษา, ธีม, Hotkey config)
  - `LibraryStore` (Dictionary, Snippets)
  - `DictationHistoryStore`
  - `MeetingHistoryStore`
  - `AssistantHistoryStore` + `TaskStore`
- [x] คง `WipaStore` เป็น Facade ชั่วคราวในช่วงเปลี่ยนผ่าน เพื่อให้โค้ดที่ยังไม่ย้ายยังคอมไพล์และผ่าน Test ได้ตลอด (`#3`)

### Phase 1 — Pure Refactor: แตก `WipaCoordinator` เป็น Feature Runners *(Done — `#5`, `#6`, `#7`, `#8`)*
- [x] แยก `DictationRunner` (นำร่องตัวแรกเพราะขอบเขตชัดและเล็กที่สุด) (`#5`)
- [x] แยก `AssistantRunner` (แยกการสั่งงานออกจาก Task Board และ Log History) (`#6`)
- [x] แยก `MeetingCaptureRunner` (Live Recording/Capture/Digest) และ `MeetingPostProcessRunner` (คิวสรุป/แปล/ถอดเทปใหม่สำหรับประวัติ) (`#7`)
- [x] ลบ `coordinator.isBusy` และ `coordinator.errorMessage` กลาง ให้แต่ละ Runner/Store จัดการสถานะและ error ของตัวเอง (`#8`)

### Phase 2 — UI Redesign: แยก Command vs. History ในแต่ละฟีเจอร์ *(Done — `#10`, `#11`, `#12`, `#13`)*
- [x] **Dictation:** แยก `DictationCommandView` กับ `DictationHistoryView` (`#10`)
- [x] **Meetings:** แยก `MeetingLiveStudioView` (สั่งงาน/อัดสด) กับ `MeetingLibraryView` (จัดการประวัติ) และลบ workaround `showPastMeetingDuringLive` (`#11`)
- [x] **Assistant:** แยก `AssistantCommandView` กับ `AssistantArchiveView` (Run Logs + Task Board) (`#12`)
- [x] *(Optional Desktop)* เพิ่ม Multi-Window / Pop-out สำหรับ `Live Meeting Studio` และ `Quick Assistant` (`#13`)

### Phase 3 — Cross-Platform Core Alignment & Service Modularization *(Done)*
- [x] แตก `AIService.swift` (3,816 บรรทัด) เป็นโมดูลย่อยใน `Services/Providers/` (`GeminiProvider`, `OpenAIProvider`, `AnthropicProvider`, `LocalFallbackProvider`, `AIConnectionAndDiscovery`, `AIDictationPipeline`, `AIMeetingIntelligence`, `AIMeetingAskAndSlides`, `AIAgentPlanner`)
- [x] แตก God Files ฝั่ง Capture/UI/Models (`SystemMeetingCaptureService`, `FloatingMeetingBarController`/`View`, `WipaModels` ตามโดเมน, `AgentWorkspaceView`/`AgentTaskBoardView`/`AgentTaskSheets`)
- [x] จัดโครงสร้างโฟลเดอร์ `Services/` เป็น `Providers/`, `Audio/`, `Platform/`, `Integrations/` และขยาย `PlatformHardwarePorts` (`SoundFeedbackPort`, `FloatingBarPresentationPort`, `AudioCapturePort.activeMode`) พร้อมถอด `import AppKit` ออกจาก `Core/` และ `Storage/`
- [x] แยก `HUDStateStore` ออกจาก `WipaStore` (ตัด 30Hz redraw ข้ามหน้าต่าง) และย้าย Views ส่วนใหญ่ไป observe Feature Stores โดยตรง
- [x] เชื่อม `shared/core` (`wipa-core-ffi`) แบบ static library เข้า `macos/Package.swift` ผ่าน `CWipaCore` + `WipaCoreBridge.swift` พร้อมย้าย `silence_guard` และเชื่อม `slide_dedup` dHash ให้รันบน Rust จริง
- [x] อัปเดต `scripts/check-architecture.py` ให้ตรวจขอบเขต Platform-Agnostic (`Core/`, `Features/`, `Models/`, `Storage/` ห้าม import AppKit/ScreenCaptureKit/Carbon/AVFoundation และ `Features/` ห้ามเรียก macOS hardware singletons ตรงๆ)

### Verification Gate (ต้องผ่านทุก Phase)
```bash
python3 scripts/check-architecture.py
./scripts/build-core.sh
cd macos && swift test
```

---

## 8. แนวทางจัดการงานแทรก (Change & Stage Management Workflow)

เมื่อต้องทำทั้ง **Refactor โครงสร้างใหญ่** ควบคู่กับ **แก้บั๊กด่วน (Bugfix)** และ **เพิ่มฟีเจอร์ใหม่ (Feature)** แนะนำให้ใช้ระบบ **GitHub Issues + GitHub Projects (Kanban) + Branch Discipline** ดังนี้:

### 8.1 ใช้ GitHub Issues + Labels แยกประเภทงานชัดเจน
- **Type Labels:** `type:refactor`, `type:bug`, `type:feature`, `type:docs`
- **Area Labels:** `area:dictation`, `area:meetings`, `area:assistant`, `area:core`, `area:platform-macos`
- **Priority Labels:** `P0-urgent` (แก้ทันที), `P1-high`, `P2-normal`
- **Epic / Milestone:** ผูก Issue ย่อยของแผนนี้เข้า Milestone เช่น `Modular Redesign — Phase 0`, `Phase 1`, `Phase 2`

### 8.2 ใช้ GitHub Projects (Board) เห็น Stage ของทุกงานในหน้าเดียว
แนะนำ 6 คอลัมน์มาตรฐาน:
1. **`Backlog`** — ไอเดีย/งานที่ยังไม่หยิบทำ (รวมรายการจาก `docs/BACKLOG.md`)
2. **`Ready`** — ผ่านการแตกงานและกำหนดเงื่อนไขเสร็จ (Acceptance Criteria) แล้ว พร้อมลงมือ
3. **`In Progress`** — กำลังทำอยู่ *(จำกัด WIP ไม่เกิน 1–2 งานต่อคน เพื่อไม่ให้โค้ดตีกัน)*
4. **`In Review / Verify`** — เปิด PR แล้ว รอเช็ก Guardrails (`check-architecture.py`, `swift test`) และทดสอบจริง
5. **`Blocked / On Hold`** — ติดงานอื่นหรือรอตัดสินใจ
6. **`Done`** — Merge เข้า `main` และปิด Issue แล้ว

### 8.3 กฎการแตก Branch เมื่อมีงานแทรก (ป้องกันโค้ดชนกันระหว่าง Refactor)
1. **1 Issue = 1 Branch สั้นๆ = 1 PR เล็กๆ** (อย่าดอง Branch Refactor ใหญ่ๆ ไว้นานหลายสัปดาห์):
   - แก้บั๊กด่วน: `fix/<issue-id>-short-desc` (แตกจาก `main` → รีบ merge กลับ `main` ก่อน)
   - Refactor ทีละชิ้นเล็ก: `refactor/<issue-id>-audio-arbiter`, `refactor/<issue-id>-dictation-store`
   - ฟีเจอร์ใหม่: `feat/<issue-id>-short-desc`
2. **ห้ามปน Refactor กับ Feature/Bugfix ใน PR เดียวกัน:**
   - ถ้าเจอบั๊กระหว่าง Refactor → เปิด Issue ใหม่ แล้วแก้แยก PR (หรือแก้บั๊กให้เสร็จก่อนแล้วค่อย rebase branch refactor)
   - ถ้าอยากแทรกฟีเจอร์ใหม่ในพื้นที่ที่กำลังจะ Refactor → ให้ถามก่อนว่า **ทำหลัง Phase 0–1 เสร็จจะง่ายกว่าไหม** ถ้าไม่ด่วนให้ใส่ `Ready` รอไว้หลังจุดนั้น ถ้าด่วนให้ทำแยก PR และเขียน Test ครอบไว้
3. **ใช้ Strangler Fig Pattern (ค่อยๆ เปลี่ยนทีละชิ้นบน `main`):**
   - ทุก PR ของ Phase 0–1 ต้อง **compile ผ่าน + `swift test` ผ่าน + ใช้งานแอปได้ปกติ** เพื่อให้ `main` พร้อมปล่อย release หรือแทรก hotfix ได้ตลอดเวลา
4. **เชื่อม PR กับ Issue อัตโนมัติ:**
   - ใส่ `Closes #<issue-id>` ในคำอธิบาย PR เพื่อให้เมื่อ Merge แล้ว GitHub ปิด Issue และย้ายการ์ดไป `Done` ให้อัตโนมัติ
