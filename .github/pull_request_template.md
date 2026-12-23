## Summary / สรุปการเปลี่ยนแปลง

<!-- อธิบายสั้นๆ ว่า PR นี้ทำอะไร และทำไม -->

**Related Issue:** Closes #

---

## Change Type / ประเภทของ PR (เลือกเพียง 1 ประเภทหลัก — ห้ามปน Refactor กับ Feature/Bugfix)

- [ ] `type:bug` — Bugfix (แก้บั๊ก)
- [ ] `type:feature` — Feature / Enhancement (เพิ่มฟีเจอร์)
- [ ] `type:refactor` — Pure Refactor (ปรับโครงสร้าง โดยไม่เปลี่ยนพฤติกรรมเดิม)
- [ ] `type:docs` — Documentation / Config

## Area / ขอบเขตที่กระทบ

- [ ] Dictation
- [ ] Meetings
- [ ] Assistant / Tasks
- [ ] Shared Platform (`AudioSessionArbiter`, Ports, Stores, Settings)
- [ ] Shared Core (`shared/` schemas, pricing, prompts, Rust/Wasm)
- [ ] Docs / CI

---

## Architecture & Wipa Hard Rules Checklist

- [ ] **No Wrapper Bypass:** ไม่เรียก `URLSession` หรือ AI Provider URLs นอก `AIService.swift`, `SlideOCRService.swift`, หรือ `Services/Providers/`
- [ ] **Mandatory Metering:** ทุกการเรียก AI/ASR/OCR/CLI บันทึกผ่าน `AIUsageTracker.shared.record(...)` และใช้ `@TaskLocal AIUsageContext.current`
- [ ] **Shared Single Source of Truth:** ถ้าแก้โมเดล/ราคา/Prompt ได้อัปเดต `shared/` และ sync ไฟล์ฝั่งแพลตฟอร์มแล้ว
- [ ] **Bilingual UI:** ข้อความผู้ใช้บน macOS ใช้ `L10n.t("ไทย", "English")`
- [ ] **Destructive Confirmation:** การลบข้อมูลหรือเคลียร์ประวัติมีการยืนยันจากผู้ใช้
- [ ] **No Secrets / Model Weights:** ไม่มี API key, ไฟล์เสียง หรือ model weights ติดมาใน commit

---

## Verification / การทดสอบ

- [ ] `python3 scripts/check-architecture.py`
- [ ] `cd macos && swift test`
- [ ] `./scripts/build-core.sh` *(ถ้ามีการแก้ไข `shared/core`)*
- [ ] Manual smoke test บนแอปจริง (ระบุสิ่งที่ทดสอบด้านล่าง)

### Test Notes / บันทึกการทดสอบ
<!-- เช่น ทดสอบอัดประชุมพร้อมเปิดดูประวัติเก่า, ทดสอบคีย์ลัด Dictation, ฯลฯ -->
