# TODO - เตรียมส่งขึ้น GitHub (เช็กลิสต์ภายใน)

## สถานะก่อน push
- โฟลเดอร์: repo นี้ (`.\` จาก PowerShell ที่เปิดที่โฟลเดอร์โปรเจกต์)
- branch: `main`
- remote เป้าหมาย: `https://github.com/tps2015gh/DriveHealthTool.git`
- ก่อน push: คอมมิตไฟล์โปรเจกต์ทั้งหมด (`README.md`, `QUICKSTART.html`, `PROGRAM-SCREEN.html`, `Disk-Activity-Monitor.ps1`, `screenshots\`) → `git status` ต้องขึ้น `working tree clean`
- pre-commit guard: ติดตั้งแล้ว (`git config core.hooksPath .githooks`)
- `.\Check-SensitiveData.ps1`: ต้องขึ้น `Clean: ... no sensitive data found`
- ประวัติ Git ถูกสร้างใหม่ทั้งหมด → ไม่มี commit เก่าที่เคยมีข้อมูลจริง
- ตัวอย่างใน `examples\` เป็น placeholder ล้วน (ไม่มี label/serial จริง)
- `out\` ถูก git-ignore — อย่า `git add`
- `AUDIT-*.md` และ `PUSH-REVIEW-TH.md` เป็นรายงานตรวจสอบภายใน — อย่า `git add` ขึ้น repo สาธารณะ
- ไฟล์ `..\DriveHealthTool.zip` ข้างโฟลเดอร์ต้องสร้างใหม่หลังคอมมิตสุดท้าย และตรวจเนื้อหาเอง (โปรแกรมสแกนข้ามไฟล์ `.zip`)

## เช็กลิสต์ก่อน push
- [x] อัปเดต `README.md` เป็นสองภาษา พร้อมหัวข้อความเห็น และภาพหน้าจอด้านบน
- [x] อัปเดต `QUICKSTART.html` และ `PROGRAM-SCREEN.html` ให้ตรงกับ repo จริง
- [ ] `git status` → ต้องขึ้น `working tree clean`
- [ ] `.\Check-SensitiveData.ps1` → ต้องขึ้น `Clean: ...`
- [ ] สร้าง repository เปล่าชื่อ `DriveHealthTool` บน GitHub (เลือก **Add README / LICENSE / .gitignore = ไม่เลือก**)
- [ ] `git remote add origin https://github.com/tps2015gh/DriveHealthTool.git`
- [ ] `git branch -M main`
- [ ] `git push -u origin main`
- [ ] เปิดหน้า GitHub ตรวจว่า `screenshots\` แสดงผลถูกต้อง และไม่มีข้อมูลจริงปนมา
- [ ] สร้าง `DriveHealthTool.zip` ใหม่หลังคอมมิตสุดท้าย
- [ ] (แนะนำ) เปิด Secret scanning / Branch protection ใน Settings ของ repo

## ถ้า remote เคยเพิ่มแล้ว
```powershell
git remote -v
git remote set-url origin https://github.com/tps2015gh/DriveHealthTool.git
git push -u origin main
```

## หลังเปิดเครื่องใหม่
- [ ] monitor จะหยุดไปกับการปิดเครื่อง → เริ่มใหม่:
      `.\Disk-Activity-Monitor.ps1 -DriveLetter C -Port 8765` แล้วเปิด http://localhost:8765/
      (หรือเลือกไดรฟ์อื่น เช่น `D` หากเสียบไดรฟ์ USB กลับมา — ต้องใช้ PowerShell 7+)
- [ ] ถ้าจะซ่อมดิสก์ต่อ:
      `.\Check-Drive.ps1 -DriveLetter D` → `.\Fix-Drive.ps1` → `.\Clear-StorageWarning.ps1 -DriveLetter D`
- [ ] อ่าน `SECURITY.md` อีกครั้งก่อน push หากพบข้อมูลจริงใน `out\` (โฟลเดอร์นี้ถูก git-ignore อยู่แล้ว)

---
หมายเหตุ: ไฟล์นี้เป็นแนวทางภายในเท่านั้น ไม่มี secret หรือ URL ที่เป็นความลับเก็บไว้ใน repo
