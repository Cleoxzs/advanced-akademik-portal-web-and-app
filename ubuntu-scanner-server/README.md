# Server Scanner Standby (Ubuntu Linux)

Server ini menjalankan `scanner.html` secara standby 24 jam agar siswa & guru tinggal scan QR/kartu tanpa perlu login atau membuka tab apa pun.

## Cara Pasang di Ubuntu Linux

```bash
# 1. Clone repo ke /opt/sekolahin-portal
sudo git clone https://github.com/Cleoxzs/advanced-akademik-portal-web-and-app.git /opt/sekolahin-portal

# 2. Pastikan Node.js terpasang (v18+)
node -v

# 3. Pasang & jalankan service systemd agar auto-start saat boot
sudo cp /opt/sekolahin-portal/ubuntu-scanner-server/scanner.service /etc/systemd/system/sekolahin-scanner.service
sudo systemctl daemon-reload
sudo systemctl enable --now sekolahin-scanner
sudo systemctl status sekolahin-scanner
```

Setelah aktif, buka di kiosk/browser gerbang sekolah:
- `http://<IP-SERVER-UBUNTU>:8765` (otomatis langsung membuka `scanner.html` standby)
- Dan isi `UBUNTU_SCANNER_URL` di `js/config.js` dengan alamat tersebut agar bisa diakses langsung dari Dashboard Staff.
