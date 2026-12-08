# TODO - เตรียมส่งขึ้น GitHub

## สถานะก่อนปิดเครื่อง
- โฟลเดอร์: repo นี้ (`.\` จาก PowerShell ที่เปิดที่โฟลเดอร์โปรเจกต์)
- branch: `main` / commit ล่าสุด: `a9e3f6a`
- working tree: **สะอาด** (ไม่มีไฟล์แก้ยังไม่ commit)
- remote: **ยังไม่มี** (รอ URL / key จากคุณ)
- pre-commit guard: ติดตั้งแล้ว (`git config core.hooksPath .githooks`)
- `.\Check-SensitiveData.ps1`: ผ่าน (0 findings)
- ประวัติ Git ถูกสร้างใหม่ทั้งหมด → ไม่มี commit เก่าที่เคยมีข้อมูลจริง
- ตัวอย่างใน `examples\` เป็น placeholder ล้วน (ไม่มี label/serial จริง)

## เช็กลิสต์ก่อน push
- [ ] เปิด PowerShell ที่โฟลเดอร์โปรเจกต์ (repo นี้)
- [ ] `git status` → ต้องขึ้น `working tree clean`
- [ ] `.\Check-SensitiveData.ps1` → ต้องขึ้น `Clean: ... no sensitive data found`
- [ ] สร้าง repository เปล่าบน GitHub (เลือก **Add README / LICENSE / .gitignore = ไม่เลือก** เพื่อไม่ให้ conflict)
- [ ] `git remote add origin https://github.com/<your-username>/<your-repo-name>.git`
- [ ] `git branch -M main`
- [ ] `git push -u origin main`
- [ ] เปิดหน้า GitHub ตรวจไฟล์ว่าตรงกับ `DriveHealthTool.zip` และไม่มีข้อมูลจริงปนมา
- [ ] (แนะนำ) เปิด Secret scanning / Branch protection ใน Settings ของ repo
- [ ] เก็บไฟล์ `DriveHealthTool.zip` ที่อยู่ข้างๆ โฟลเดอร์ repo ไว้เป็น backup ก่อนปิดเครื่อง

## ถ้า remote เคยเพิ่มแล้ว
```powershell
git remote -v
git remote set-url origin https://github.com/<your-username>/<your-repo-name>.git
git push -u origin main
```

## หลังเปิดเครื่องใหม่
- [ ] monitor จะหยุดไปกับการปิดเครื่อง → เริ่มใหม่:
      `.\Disk-Activity-Monitor.ps1 -DriveLetter D -Port 8765` แล้วเปิด http://localhost:8765/
- [ ] ถ้าจะซ่อมดิสก์ต่อ:
      `.\Check-Drive.ps1 -DriveLetter D` → `.\Fix-Drive.ps1` → `.\Clear-StorageWarning.ps1 -DriveLetter D`
- [ ] อ่าน `SECURITY.md` อีกครั้งก่อน push หากพบข้อมูลจริงใน `out\` (โฟลเดอร์นี้ถูก git-ignore อยู่แล้ว)

---
หมายเหตุ: ไฟล์นี้เป็นแนวทางเท่านั้น ไม่มี secret หรือ URL จริงเก็บไว้ใน repo ครับ
