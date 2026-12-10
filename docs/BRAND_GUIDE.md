# Wipa (วิภา) — Brand Identity & UI Design Guide

> **Core Philosophy: “Quiet Luminance” — ล้ำสมัย แต่สบายตา ไม่ล้าแม้ใช้งานต่อเนื่องทั้งวัน**

**Wipa (วิภา)** แปลว่า *แสงสว่าง รัศมี และความกระจ่าง* — งานออกแบบของ Wipa จึงผสานความ **ล้ำสมัยแบบ Voice Intelligence** (กระจกแก้ว Liquid Glass, แสงหักเหปริซึม และคลื่นเสียงมีชีวิต) เข้ากับความ **สงบ สบายตา และเป็นมิตรต่อสายตาในระยะยาว** เพื่อให้ผู้ใช้ทำงานกับเสียง อ่านสรุปประชุม และสั่งงาน AI ได้ตลอดทั้งวันโดยไม่รู้สึกแสบตาหรือล้าสายตา

---

## 1. หลักการออกแบบไม่ให้ล้าตา (The 90 / 8 / 2 Visual Budget)

หัวใจสำคัญของความ *“ล้ำแต่ไม่ล้า”* คือการจำกัดแสงและสีสดให้อยู่เฉพาะจุดที่มีความหมาย ไม่สาดนีออนหรือเกรเดียนต์เต็มหน้าจอ:

| สัดส่วน | บทบาท | การนำไปใช้จริงในแอป |
| :--- | :--- | :--- |
| **90% Calm Neutrals** | พื้นที่พักสายตาและพื้นที่อ่านเนื้อหา | พื้นหลัง Alabaster โทนเย็นอ่อน (Light) หรือ Deep Obsidian Slate (Dark) **ห้ามใช้ `#000000` ตัด `#FFFFFF` ตรงๆ** เพื่อลดอาการตัวอักษรฟุ้ง (Halation) |
| **8% Quiet Structure** | ขอบเส้นบาง การแบ่งชั้น และแท็กสถานะ | เส้นขอบ `1px` โปร่งแสง (`8%–9%`), พื้นป้ายสถานะสีพาสเทล/โปร่งบาง (`9%–14%`), และพื้นกระจกฝ้าเฉพาะ Sidebar / HUD |
| **2% Prism Luminance** | จุดปล่อยพลังความ “ล้ำ” | App Icon, แสงขอบของ Floating HUD ตอนกำลังฟังเสียง, คลื่นเสียงสด (Live Waveform), ประกายดาวตอน AI คิด และปุ่ม Primary CTA |

> **กฎเหล็กสำหรับพื้นที่อ่านข้อความ (Solid Reading Panes):** ห้ามวางพื้นกระจกเบลอ (Blur/Glassmorphism) หลังข้อความถอดเสียง สรุปประชุม หรือช่องแก้ไขข้อความ — ให้ใช้กระจกฝ้าเฉพาะส่วนควบคุม (Sidebar, Floating HUD, Popover) เท่านั้น เพื่อให้สายตาโฟกัสกับตัวอักษรไทย-อังกฤษได้คมชัดที่สุด

---

## 2. ระบบโลโก้ (Logo System)

### Primary App Icon — *Frosted Crystal “Wi” (Fusion A)*
- **ไฟล์ต้นฉบับในโปรเจกต์:**
  - macOS App Bundle Icon: `Assets/macos/AppIcon.icns` และ `Assets/AppIcon.png` (1024×1024 ตามมาตรฐาน macOS HIG)
  - In-App / Web / Cross-Platform Mark: `Assets/WipaLogo.png` และ `Sources/Wipa/Resources/WipaLogo.png`
- **สัญลักษณ์:**
  - **`W` แบบริบบิ้นแก้วขุ่น 3 มิติ:** สื่อถึงคลื่นเสียงที่ลื่นไหลและความโปร่งใสของเทคโนโลยี
  - **`i` เล็กพร้อมจุดดาว 4 แฉก:** เชื่อมชื่อ **Wi**pa กับ Voice **i**ntelligence และความหมายของคำว่า *วิภา* (แสงประกายแห่งปัญญา)
  - **พื้นไล่เฉด `Cyan → Cobalt → Violet`:** ให้คอนทราสต์สูง มองเห็นชัดทันทีบน Dock ทั้งโหมดมืดและสว่าง

### การใช้งานในบริบทต่างๆ
- **App Dock / App Store / Splash:** ใช้ไอคอนเต็มสี 3 มิติ (`AppIcon.icns` / `WipaLogo.png`)
- **Sidebar Header / Popover Header:** ขนาด `28–36pt` พร้อมเงาฟุ้งสีน้ำเงินบางๆ (`opacity 0.20, radius 3–4`)
- **macOS Menu Bar:** ใช้ไอคอนแบบ **Monochrome Template** (สีเดียวตามธีมระบบ เช่น `waveform` หรือสัญลักษณ์ `Wi` ขาวดำ) ห้ามใช้โลโก้ไล่เฉดสีเต็มใน Menu Bar
- **Clear Space:** เว้นระยะรอบโลโก้อย่างน้อย `25%` ของความกว้างไอคอนทุกด้าน
- **Wordmark Pairing:**
  - หลัก: **Wipa** (SemiBold, tracking `-0.02em`)
  - ไทย-อังกฤษ: **Wipa • วิภา** พร้อมซับไตเติล `Voice Intelligence` สีรอง (`Text Secondary`)

### สิ่งที่ควรทำและไม่ควรทำ (Do / Don't)
- **Do:** วางโลโก้บนพื้น Neutral เรียบ (`#F6F7FA`, `#FFFFFF`, `#10131B`, `#191E2B`) เพื่อให้ความใสและขอบแก้วโดดเด่น
- **Don't:** ห้ามใส่เงาเรืองแสงสีจัด (Neon Outer Glow) รอบตัวอักษรเนื้อหา, ห้ามยืด/บิดสัดส่วนไอคอน, ห้ามวางโลโก้ลงบนพื้นสีสดที่แข่งกับโทนฟ้า-ม่วง

---

## 3. ระบบสีเพื่อความสบายตา (Anti-Fatigue Color Palette)

ออกแบบแยก **Light Mode** และ **Dark Mode** โดยเฉพาะ โดยควบคุมค่า Contrast ให้คมชัดระดับ **WCAG AA / AAA (6:1 ถึง 14:1)** แต่ไม่กระแทกตาจนเกิดอาการล้า

### 3.1 พื้นผิวและตัวอักษร (Calm Neutral Surfaces)

| Token | Light Mode (Daylight Alabaster) | Dark Mode (Obsidian Slate) | การใช้งาน |
| :--- | :--- | :--- | :--- |
| `bg.canvas` | `#F6F7FA` | `#10131B` | พื้นหลังหลักของหน้าต่าง (ลดแสงจ้ากว่า `#FFFFFF` และลด Halation กว่า `#000000`) |
| `bg.sidebar` | `rgba(246, 247, 250, 0.78)` + Blur | `rgba(20, 24, 34, 0.78)` + Blur | แถบด้านข้างแบบ macOS Vibrancy |
| `bg.surface` | `#FFFFFF` | `#181D29` | การ์ดเนื้อหา, พื้นที่อ่าน Transcript และสรุปประชุม |
| `bg.elevated` | `#FFFFFF` + Soft Shadow | `#202636` | กล่องอินพุต, Popover, Modal |
| `bg.subtle` | `#EDF0F6` | `#141824` | แถบเครื่องมือรอง, ช่องโค้ด, พื้นหลัง Hover |
| `border.hairline` | `rgba(15, 23, 42, 0.08)` | `rgba(226, 232, 240, 0.09)` | เส้นแบ่งและขอบการ์ด `1px` |
| `border.specular` | `rgba(255, 255, 255, 0.85)` | `rgba(255, 255, 255, 0.12)` | ขอบแสงด้านบน `1px` ของผิว Glass/HUD เพื่อความล้ำ |
| `text.primary` | `#141925` *(Contrast ~15:1)* | `#E8ECF4` *(Contrast ~13.8:1)* | หัวข้อและเนื้อหาหลัก (นุ่มกว่าดำล้วน/ขาวล้วน) |
| `text.secondary` | `#525C70` *(Contrast ~6.2:1)* | `#9BA5B8` *(Contrast ~6.8:1)* | คำอธิบายย่อย, เวลา, ซับไตเติล |
| `text.tertiary` | `#7D889E` | `#697388` | Placeholder, คีย์ลัด (`⌥Space`), Metadata |

### 3.2 แสงปริซึมประจำแบรนด์ (Signature Prism — ใช้เฉพาะ 2% ของจอ)

| Token | Hex | การใช้งาน |
| :--- | :--- | :--- |
| `brand.cyan` | `#06B6D4` | จุดเริ่มต้นเกรเดียนต์, คลื่นเสียงสด |
| `brand.cobalt` | `#2563EB` | แกนกลางแบรนด์, ปุ่ม Primary Action |
| `brand.violet` | `#7C3AED` | ปลายเกรเดียนต์, สถานะ AI กำลังประมวลผล |
| `brand.prismGradient` | `linear-gradient(135deg, #06B6D4 0%, #2563EB 52%, #7C3AED 100%)` | โลโก้, ขอบ Floating HUD ตอนอัดเสียง, แถบ Progress พิเศษ |

### 3.3 สีสื่อความหมายตาม 3 เวิร์กโฟลว์หลัก (Workflow Semantic Accents)

ปรับโทนสีให้ **กลมกลืน ไม่สั่นสะเทือนสายตา** ทั้งในโหมดสว่างและมืด โดยใช้พื้นป้ายแบบโปร่งบาง (`9%–14%`) แทนพื้นทึบ:

| โหมด / สถานะ | Light Mode (Ink / Tint Bg) | Dark Mode (Ink / Tint Bg) | ความหมาย |
| :--- | :--- | :--- | :--- |
| **พิมพ์เสียง (Dictation)** | `#0284C7` / `rgba(2, 132, 199, 0.10)` | `#38BDF8` / `rgba(56, 189, 248, 0.14)` | พิมพ์ด้วยเสียง, คีย์ลัด `⌥Space` |
| **บันทึกประชุม (Meetings)** | `#DB2777` / `rgba(219, 39, 119, 0.09)` | `#F472B6` / `rgba(244, 114, 182, 0.14)` | อัดเสียงประชุม, เก็บสไลด์, สรุป |
| **ผู้ช่วยวิภา (AI Agent)** | `#B45309` *(ข้อความ)* / `#D97706` *(ไอคอน)* / `rgba(217, 119, 6, 0.10)` | `#FBBF24` / `rgba(251, 191, 36, 0.14)` | สั่งงาน Agent `⌥⇧Space`, Action Items *(ใช้ `#B45309` สำหรับตัวอักษร Light Mode เพื่อผ่าน WCAG AA ~5.0:1)* |
| **AI Thinking / Dictionary** | `#6D28D9` / `rgba(109, 40, 217, 0.09)` | `#A78BFA` / `rgba(167, 139, 250, 0.14)` | กำลังเกลาคำ, วิเคราะห์, คลังคำศัพท์ |
| **พร้อมใช้งาน (Ready)** | `#059669` | `#34D399` | สถานะเชื่อมต่อปกติ / สำเร็จ |
| **กำลังอัด / หยุด (Record)** | `#E11D48` | `#FB7185` | จุดบันทึกเสียง (สี Rose-Crimson นุ่มกว่าแดงสด `#FF0000`) |

---

## 4. ฟอนต์และการจัดวางภาษาไทย-อังกฤษ (Thai-First Comfortable Typography)

ภาษาไทยมีสระบน-ล่างและวรรณยุกต์หลายชั้น หากระยะห่างบรรทัดแคบเกินไปจะทำให้ตาเกร็งเร็วมาก:

### ชุดฟอนต์แนะนำ
- **Native macOS / iOS:** ใช้ `SF Pro` คู่กับระบบฟอนต์ไทยของ Apple (`Sukhumvit Set` / `Thonburi`) เพื่อความคมระดับ Retina และน้ำหนักกลมกลืนกับ macOS
- **Web / Windows / Android / Marketing:** ใช้ **IBM Plex Sans Thai** คู่กับ **Inter** (เส้นสะอาด ทันสมัย หัวตัวอักษรเปิดกว้าง อ่านยาวๆ ไม่ล้าตา)
- **ตัวเลขเวลา & คีย์ลัด:** `SF Mono` หรือ `JetBrains Mono` เปิด `tabular-nums` (ตัวเลขกว้างเท่ากัน ทำให้เวลาอัดเสียง `01:24:08` ไม่สั่นซ้าย-ขวา)

### สเกลตัวอักษรและระยะบรรทัด (Comfort Scale)

| ระดับ | ขนาด | น้ำหนัก | Line Height | หมายเหตุ |
| :--- | :--- | :--- | :--- | :--- |
| **Window Title** | `22–24pt` | SemiBold (600) | `1.30` | tracking `-0.02em` |
| **Section Heading** | `16–17pt` | SemiBold (600) | `1.40` | หัวข้อสรุปประชุม / Action Items |
| **UI Body / Controls** | `13–14pt` | Regular/Medium | `1.50` | เมนู ปุ่ม การ์ดรายการ |
| **Long Reading (Transcript / Summary)** | `14.5–15pt` | Regular (400) | **`1.65–1.70`** | **เว้นช่องวรรณยุกต์ไทยให้หายใจได้**, ความกว้างบรรทัดสูงสุด `64–72 ตัวอักษร` |
| **Caption / Shortcut** | `11–12pt` | Medium (500) | `1.40` | Metadata, คีย์ลัด, เวลา |

---

## 5. ภาษาดีไซน์ “ล้ำแบบสงบ” (Glass, Surfaces & Motion)

### 5.1 ผิววัสดุ (Liquid Glass with Restraint)
- **Floating HUD (`⌥Space` / `⌥⇧Space`):** แคปซูลกระจกรมดำโปร่งแสง (`#111521` ที่ `84% opacity` + Backdrop Blur `24px`) ล้อมด้วยขอบแสง `1px` ที่เปลี่ยนสีนุ่มๆ ตามโหมดที่ทำงานอยู่ และขอบ Specular ด้านบนบางเฉียบ — ดูล้ำเหมือนอุปกรณ์ AI ยุคใหม่ แต่ขนาดกะทัดรัดไม่บังงาน
- **Reading Cards & Lists:** พื้นทึบเรียบ (`bg.surface`) ขอบโค้ง `12–14pt` (Continuous Corner Style แบบ Apple) เส้นขอบ `1px hairline` ใช้ช่องว่าง (Whitespace) แทนเส้นตีกรอบรกๆ

### 5.2 กฎการเคลื่อนไหว (Still When Idle, Alive When Listening)
- **ขณะพัก (Idle):** **ต้องนิ่ง 100%** — ไม่มีแอนิเมชันกระพริบ ไม่มีเกรเดียนต์ไหล ไม่มีแสงวูบวาบขณะผู้ใช้กำลังอ่านหรือพิมพ์
- **ขณะฟังเสียง (Listening):** แท่งคลื่นเสียงแคปซูลตอบสนองตามระดับเสียงจริงแบบนุ่มนวล (`easeOut 80ms`) พร้อมแสงขอบ HUD เรืองเบาๆ
- **ขณะ AI คิด (Processing):** แสง Starlight Shimmer กวาดผ่านอย่างนุ่มนวล (`1.8s ease-in-out`) และรองรับ `Reduce Motion` ของระบบ
- **การเปลี่ยนหน้า / Popover:** Spring กระชับสไตล์ macOS (`response: 0.24, dampingFraction: 0.86`)

---

## 6. น้ำเสียงและภาษาของแบรนด์ (Voice & Tone)

- **บุคลิกของ “วิภา”:** ฉลาด สุขุม กระชับ และเป็นธรรมชาติเหมือนผู้ช่วยมือโปรที่อยู่ข้างๆ ไม่พูดเยิ่นเย้อ ไม่ใช้ศัพท์แปลตรงตัวแข็งๆ
- **ตัวอย่างข้อความ UI:**
  - *ดี:* “กำลังฟัง...” / “เกลาคำเรียบร้อย” / “พร้อมใช้งาน” / “เก็บสไลด์แล้ว”
  - *หลีกเลี่ยง:* “ระบบกำลังดำเนินการบันทึกเสียงของคุณ โปรดรอสักครู่...” (ยาวและเป็นทางการเกินไป)

---

## 7. Design Tokens พร้อมใช้สำหรับนักพัฒนา

### 7.1 CSS Custom Properties (สำหรับ Web / Docs / Marketing)

```css
:root {
  /* Light Mode — Daylight Alabaster */
  --wipa-bg-canvas: #F6F7FA;
  --wipa-bg-surface: #FFFFFF;
  --wipa-bg-subtle: #EDF0F6;
  --wipa-border-hairline: rgba(15, 23, 42, 0.08);
  --wipa-border-specular: rgba(255, 255, 255, 0.85);

  --wipa-text-primary: #141925;
  --wipa-text-secondary: #525C70;
  --wipa-text-tertiary: #7D889E;

  /* Signature Prism (2% budget) */
  --wipa-prism-cyan: #06B6D4;
  --wipa-prism-cobalt: #2563EB;
  --wipa-prism-violet: #7C3AED;
  --wipa-prism-gradient: linear-gradient(135deg, #06B6D4 0%, #2563EB 52%, #7C3AED 100%);

  /* Workflow Semantic Accents */
  --wipa-mode-dictation: #0284C7;
  --wipa-mode-dictation-soft: rgba(2, 132, 199, 0.10);
  --wipa-mode-meetings: #DB2777;
  --wipa-mode-meetings-soft: rgba(219, 39, 119, 0.09);
  --wipa-mode-agent: #B45309;
  --wipa-mode-agent-icon: #D97706;
  --wipa-mode-agent-soft: rgba(217, 119, 6, 0.10);
  --wipa-mode-ai: #6D28D9;
  --wipa-status-ready: #059669;
  --wipa-status-recording: #E11D48;

  /* Thai-Comfortable Typography */
  --wipa-font-sans: "Inter", "IBM Plex Sans Thai", -apple-system, BlinkMacSystemFont, sans-serif;
  --wipa-font-mono: "SF Mono", "JetBrains Mono", ui-monospace, monospace;
  --wipa-leading-reading: 1.68;
}

@media (prefers-color-scheme: dark) {
  :root {
    /* Dark Mode — Deep Obsidian Slate (Anti-Halation) */
    --wipa-bg-canvas: #10131B;
    --wipa-bg-surface: #181D29;
    --wipa-bg-subtle: #141824;
    --wipa-border-hairline: rgba(226, 232, 240, 0.09);
    --wipa-border-specular: rgba(255, 255, 255, 0.12);

    --wipa-text-primary: #E8ECF4;
    --wipa-text-secondary: #9BA5B8;
    --wipa-text-tertiary: #697388;

    --wipa-mode-dictation: #38BDF8;
    --wipa-mode-dictation-soft: rgba(56, 189, 248, 0.14);
    --wipa-mode-meetings: #F472B6;
    --wipa-mode-meetings-soft: rgba(244, 114, 182, 0.14);
    --wipa-mode-agent: #FBBF24;
    --wipa-mode-agent-soft: rgba(251, 191, 36, 0.14);
    --wipa-mode-ai: #A78BFA;
    --wipa-status-ready: #34D399;
    --wipa-status-recording: #FB7185;
  }
}
```

### 7.2 SwiftUI Token Reference (สำหรับแอป macOS `Wipa`)

ดูไฟล์ใช้งานจริงได้ที่ [`Sources/Wipa/Theme/WipaTheme.swift`](../Sources/Wipa/Theme/WipaTheme.swift) ซึ่งประกอบด้วย `NSColor(hex:)` helper, Adaptive Light/Dark surfaces, Semantic Workflow Accents, Prism Gradient และตัวสร้างไอคอน Menu Bar `Wi` แบบ Monochrome Template

---

## 8. Cross-Platform Brand Asset Checklist

| Asset | ไฟล์ / ขนาด | สถานะ | การใช้งาน |
| :--- | :--- | :---: | :--- |
| **macOS App Icon** | `Assets/macos/AppIcon.icns`, `Assets/AppIcon.png` (`1024×1024`) | ✅ | macOS Dock, Finder, Spotlight |
| **In-App Mark (Raster)** | `Sources/Wipa/Resources/WipaLogo.png` (`1024×1024`) | ✅ | Sidebar Header, Popover, About |
| **Vector Brand Logo** | `Assets/WipaLogo.svg` | ✅ | Web App, Docs, Marketing |
| **Monochrome Mark** | `Assets/WipaMark-Mono.svg` + Native `WipaBrandAssets.menuBarIcon` | ✅ | macOS Menu Bar Template, Favicon, ลายน้ำขาวดำ |
| **Windows Icon** | `AppIcon.ico` (`16–256px` multi-size) | ⏳ เฟส Tauri/Windows | Taskbar & Explorer บน Windows |
| **GitHub Social Preview** | `1280×640` OG Banner (พื้น `#10131B` + โลโก้ + `Wipa • วิภา`) | ⏳ ก่อนเปิด `wipa-public` | แสดงบนลิงก์ GitHub / Social Share |
