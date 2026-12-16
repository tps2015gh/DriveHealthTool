# Drive Health Tools / เครื่องมือตรวจสุขภาพดิสก์

**EN:** Four small PowerShell utilities for Windows drives (read-only CHKDSK check, guided repair, dirty-volume cleanup, live disk I/O dashboard) plus one privacy scanner. Nothing is uploaded anywhere.

**TH:** ชุดสคริปต์ PowerShell ขนาดเล็กสำหรับไดรฟ์ Windows 4 ตัวสำหรับจัดการดิสก์ (ตรวจ CHKDSK แบบอ่านอย่างเดียว, ซ่อมแบบมีคำแนะนำ, เคลียร์สถานะไดรฟ์ที่ค้าง, แดชบอร์ดแสดงกิจกรรมดิสก์แบบเรียลไทม์) และอีก 1 สคริปต์สำหรับสแกนข้อมูลอ่อนไหว ข้อมูลไม่ถูกอัปโหลดไปที่ใด

---

## Screenshots / ภาพหน้าจอ

![Live disk activity dashboard](screenshots/dashboard.png)

**EN:** `Disk-Activity-Monitor.ps1` — live read/write MB/s, busy %, queue, transfers, CPU, start time, uptime and average-per-minute values, with a drive selector in the header and a TH/EN toggle.

**TH:** `Disk-Activity-Monitor.ps1` — ความเร็วอ่าน/เขียน MB/s, % การทำงาน, คิว, จำนวนครั้งการถ่ายโอน, CPU, เวลาเริ่มทำงาน, เวลาที่ทำงานมาแล้ว และค่าเฉลี่ยต่อนาที พร้อมเมนูเลือกไดรฟ์ที่หัวหน้าเว็บและปุ่มสลับภาษา TH/EN

![Bilingual quick start guide](screenshots/quickstart.png)

**EN:** `QUICKSTART.html` — printable quick start in English and Thai (EN / TH / Both switcher).

**TH:** `QUICKSTART.html` — คู่มือเริ่มต้นใช้งานภาษาอังกฤษและภาษาไทย (สลับ EN / TH / ทั้งสองภาษา) สามารถพิมพ์ได้

Open `PROGRAM-SCREEN.html` to view the running dashboard in a framed page with an extra drive selector.

เปิด `PROGRAM-SCREEN.html` เพื่อดูแดชบอร์ดที่กำลังทำงานในหน้าแบบฝัง พร้อมเมนูเลือกไดรฟ์เพิ่มเติม

---

## What this tool is for / เครื่องมือนี้ไว้ทำอะไร

| Program | What it does / หน้าที่ |
| --- | --- |
| `Check-Drive.ps1` | **EN:** Read-only `chkdsk <letter>:` scan → styled HTML report + JSON result.<br>**TH:** สแกน `chkdsk <letter>:` แบบอ่านอย่างเดียว → รายงาน HTML + ผลลัพธ์ JSON |
| `Fix-Drive.ps1` | **EN:** Reads the JSON, shows problems, lets you choose the repair scope (`/f` or `/r`), with confirmation and admin elevation.<br>**TH:** อ่านไฟล์ JSON แสดงปัญหาที่พบ ให้เลือกขอบเขตการซ่อม (`/f` หรือ `/r`) พร้อมยืนยันและสิทธิ์ผู้ดูแลระบบ |
| `Clear-StorageWarning.ps1` | **EN:** Fixes "CHKDSK clean but Storage still says Warning / Full Repair Needed" (dirty volume).<br>**TH:** แก้กรณี "CHKDSK สะอาดแต่ Storage ยังขึ้นคำเตือน / ต้องซ่อมแบบเต็ม" (ไดรฟ์สถานะสกปรก) |
| `Disk-Activity-Monitor.ps1` | **EN:** Read-only local web dashboard at `http://localhost:8765/` for live disk I/O during a repair.<br>**TH:** แดชบอร์ดเว็บในเครื่องที่ `http://localhost:8765/` แสดงข้อมูล I/O ของดิสก์แบบเรียลไทม์ขณะซ่อม (อ่านอย่างเดียว) |
| `Check-SensitiveData.ps1` | **EN:** Scans the folder for secrets before publishing.<br>**TH:** สแกนโฟลเดอร์หาข้อมูลอ่อนไหวก่อนเผยแพร่ |

> [!WARNING]
> **EN:** Repairs can change or move data. Back up important files first. The check program never modifies the drive. `chkdsk /f` fixes logical errors; `chkdsk /r` also scans bad sectors and is much slower.
>
> **TH:** การซ่อมอาจเปลี่ยนหรือย้ายข้อมูล ควรสำรองไฟล์สำคัญก่อน โปรแกรมตรวจไม่แก้ไขไดรฟ์เลย `chkdsk /f` แก้ข้อผิดพลาดเชิงตรรกะ ส่วน `chkdsk /r` สแกนเซกเตอร์เสียด้วยและช้ากว่ามาก

### Opinion / ความเห็นเกี่ยวกับโปรเจกต์นี้

**EN (from the assistant who prepared these docs):** This is a small, honest, safety-first toolset. I like that the check step is strictly read-only, that repairs require a clear choice plus confirmation, and that real drive data is kept out of the repository. It solves a specific, annoying Windows problem without pretending to be a full disk utility. Its limits are worth stating plainly: it can only find file-system issues CHKDSK detects — it does not read SMART health and cannot predict hardware failure; it has no native desktop GUI — the monitor is a local web page at localhost. The live monitor needs PowerShell 7+ because of a .NET Core API call, and publishing to GitHub is still a manual step. Overall: useful, focused, and safe if you respect the backup warning — best treated as a helper around CHKDSK, not a replacement for backups or a full diagnostic suite.

**TH (ความเห็นของผู้ช่วยที่จัดทำเอกสารนี้):** นี่คือชุดเครื่องมือที่เล็ก กระชับ และให้ความสำคัญกับความปลอดภัยก่อน ผมชอบที่ขั้นตอนตรวจเป็นแบบอ่านอย่างเดียว ที่การซ่อมต้องเลือกและยืนยันชัดเจน และที่ข้อมูลไดรฟ์จริงไม่ถูกเก็บลง repo มันแก้ปัญหา Windows ที่น่ารำคาญเฉพาะจุดโดยไม่ได้อ้างตัวเป็นโปรแกรมจัดการดิสก์เต็มรูปแบบ ข้อจำกัดก็ควรพูดให้ชัด: โปรแกรมตรวจพบเฉพาะสิ่งที่ CHKDSK ตรวจได้ ไม่ได้อ่านค่า SMART และไม่สามารถทำนายความเสียหายของฮาร์ดแวร์ได้ ไม่มีโปรแกรมเดสก์ท็อปแบบ GUI แบบดั้งเดิม (มอนิเตอร์เป็นหน้าเว็บในเครื่องที่ localhost) มอนิเตอร์ต้องใช้ PowerShell 7+ เนื่องจากเรียกใช้ API ของ .NET Core และการอัปโหลดขึ้น GitHub ยังเป็นขั้นตอนที่ทำด้วยตนเอง สรุป: มีประโยชน์ โฟกัส และปลอดภัยถ้าปฏิบัติตามคำเตือนให้สำรองข้อมูล — ควรมองเป็นผู้ช่วยรอบ ๆ CHKDSK ไม่ใช่ตัวแทนการสำรองข้อมูลหรือชุดตรวจวินิจฉัยแบบครบวงจร

---

## Requirements / ความต้องการของระบบ

**EN:** Windows 10/11 or Server · Windows PowerShell 5.1+ or PowerShell 7+ (the live monitor needs **7+**) · Administrator rights only for repair (the script can relaunch itself elevated).

**TH:** Windows 10/11 หรือ Server · Windows PowerShell 5.1+ หรือ PowerShell 7+ (มอนิเตอร์แบบเรียลไทม์ต้องใช้ **7+**) · ต้องใช้สิทธิ์ผู้ดูแลระบบเฉพาะตอนซ่อม (สคริปต์เรียกตัวเองใหม่ด้วยสิทธิ์ผู้ดูแลระบบได้)

---

## Quick start / เริ่มต้นใช้งาน

```powershell
# 1) Check drive D: (read-only) -> out\drive-D-report.html + out\drive-D-result.json
.\Check-Drive.ps1 -DriveLetter D

# 2) Review the findings, choose a repair, and fix
.\Fix-Drive.ps1
# Or point it at a specific result file:
.\Fix-Drive.ps1 -ResultPath .\out\drive-D-result.json

# 3) If CHKDSK is clean but Storage still says "Warning / Full Repair Needed":
.\Clear-StorageWarning.ps1 -DriveLetter D -DryRun   # preview only
.\Clear-StorageWarning.ps1 -DriveLetter D           # real repair (YES, then UAC)

# 4) Live disk I/O -> http://localhost:8765/
.\Disk-Activity-Monitor.ps1 -DriveLetter D -Port 8765
```

**EN:** Open `out\drive-D-report.html` in a browser. `Fix-Drive.ps1` offers: **1** quick fix (`/f`), **2** full fix + bad sectors (`/r`), **3** re-run the read-only check, **4** exit. A ready-to-print guide is [QUICKSTART.html](QUICKSTART.html).

**TH:** เปิด `out\drive-D-report.html` ในเบราว์เซอร์ `Fix-Drive.ps1` จะเสนอ **1** ซ่อมเร็ว (`/f`) **2** ซ่อมเต็ม + เซกเตอร์เสีย (`/r`) **3** รันตรวจแบบอ่านอย่างเดียวใหม่ **4** ออก คู่มือที่พิมพ์ได้คือ [QUICKSTART.html](QUICKSTART.html)

---

## Parameters / พารามิเตอร์ที่ใช้บ่อย

| Parameter | Default / ค่าเริ่มต้น | Description / คำอธิบาย |
| --- | --- | --- |
| `-DriveLetter` | `D` | Drive to check / repair / monitor · ไดรฟ์ที่จะตรวจ/ซ่อม/มอนิเตอร์ |
| `-OutputDirectory` | `.\out` | Where reports/logs are written · ตำแหน่งเก็บรายงานและล็อก |
| `-DryRun` | off | Preview the dirty-volume repair · ดูตัวอย่างโดยไม่เปลี่ยนแปลง |
| `-Force` | off | Repair even if the drive looks healthy · ซ่อมแม้ไดรฟ์ดูปกติ |
| `-ForceDismount` | off | Add `/x` to force dismount · เพิ่ม `/x` บังคับถอดไดรฟ์ |
| `-ResultPath` | none | Use a specific check JSON · ใช้ไฟล์ผลลัพธ์ JSON ที่ระบุ |
| `-NoRecheck` | off | Skip verification check · ข้ามการตรวจยืนยันหลังซ่อม |
| `-Port` | `8765` | Monitor port; next ports tried if busy · พอร์ตมอนิเตอร์ จะลองพอร์ตถัดไปถ้าไม่ว่าง |
| `-HistorySize` | `60` | Seconds in the chart / จำนวนวินาทีในกราฟ |

---

## Output files / ไฟล์ผลลัพธ์

- `out\drive-<letter>-report.html` — human-readable check report / รายงานตรวจที่อ่านง่าย
- `out\drive-<letter>-result.json` — result consumed by `Fix-Drive.ps1` / ผลลัพธ์ที่ `Fix-Drive.ps1` ใช้
- `out\drive-<letter>-fix-<timestamp>.txt` — repair log / บันทึกการซ่อม
- `out\drive-<letter>-dirty-fix-report.html` / `-dirty-fix-<timestamp>.txt` — dirty-volume repair report/log / รายงานและล็อกการเคลียร์สถานะไดรฟ์
- `examples\sample-report.html`, `examples\sample-result.json` — sanitized samples (placeholders only) / ตัวอย่างที่ลบข้อมูลจริงออกแล้ว

`out\` is git-ignored. / `out\` ถูกเพิ่มใน .gitignore แล้ว

### CHKDSK exit codes / รหัสผลลัพธ์ CHKDSK

| Code | Meaning / ความหมาย |
| --- | --- |
| `0` | No errors found / ไม่พบข้อผิดพลาด |
| `1` | Errors found and corrected / พบข้อผิดพลาดและแก้แล้ว |
| `2` | Not all corrected; dismount or restart may be needed / แก้ไม่หมด อาจต้องถอดไดรฟ์หรือรีสตาร์ท |
| `3` | Check could not complete (usually needs admin) / ตรวจไม่สำเร็จ (มักต้องใช้สิทธิ์ผู้ดูแลระบบ) |

---

## Privacy and publishing / ความเป็นส่วนตัวและการเผยแพร่

**EN:** The repo was rebuilt from sanitized files only — no real drive labels, serials, volume GUIDs or user paths. Run `.\Check-SensitiveData.ps1` and install the pre-commit guard with `git config core.hooksPath .githooks` before publishing. See [SECURITY.md](SECURITY.md) for the full policy.

**TH:** repo ถูกสร้างใหม่จากไฟล์ที่ลบข้อมูลจริงออกแล้ว — ไม่มี label, ซีเรียล, GUID ของ volume หรือพาธผู้ใช้ ควรรัน `.\Check-SensitiveData.ps1` และติดตั้ง pre-commit guard ด้วย `git config core.hooksPath .githooks` ก่อนเผยแพร่ ดู [SECURITY.md](SECURITY.md) สำหรับนโยบายฉบับเต็ม

Repository / ที่เก็บโค้ด: `https://github.com/tps2015gh/DriveHealthTool`

First publish only — skip `git remote add` if a remote already exists / เฉพาะเผยแพร่ครั้งแรก — ข้าม `git remote add` ถ้ามี remote อยู่แล้ว:

```powershell
git remote add origin https://github.com/tps2015gh/DriveHealthTool.git
git branch -M main
git push -u origin main
```

A zip for sharing is regenerated next to this folder after the final commit. Rebuild it after every edit and check its contents yourself — the privacy scanner skips `.zip` files. / ไฟล์ zip สำหรับแจกจะถูกสร้างใหม่ข้างโฟลเดอร์นี้หลังคอมมิตสุดท้าย ควรสร้างใหม่ทุกครั้งที่แก้ไฟล์และตรวจเนื้อหาเอง เพราะโปรแกรมสแกนข้ามไฟล์ `.zip`

---

## License / สัญญาอนุญาต

MIT — see [LICENSE](LICENSE). / MIT — ดู [LICENSE](LICENSE)

**EN:** Provided as-is. You are responsible for backing up your data and for the consequences of running disk repair commands.

**TH:** จัดให้ตามสภาพเดิม คุณรับผิดชอบในการสำรองข้อมูลและผลที่เกิดจากการรันคำสั่งซ่อมดิสก์เอง
