Repo cần được chuyển sang **Public** trước; VPS sẽ clone qua HTTPS không xác thực.

1. `Set-Location 'C:\Users\Vy Nguyen\Desktop\meongao\goclaw-deploy'; git add -A; git commit -m "Prepare GoClaw VPS deployment"; git push -u origin main`
2. `scp -P 2018 .\setup_vps.sh root@103.97.127.86:/root/setup_vps.sh`
3. `ssh -t -p 2018 root@103.97.127.86 "bash /root/setup_vps.sh"`

Lệnh 1 dùng Git Credential Manager để mở trình duyệt; lệnh 3 sẽ hỏi ẩn hai API key. Script cũng nhận hai tham số positional nếu cần, nhưng không nên dùng vì shell history/process list có thể lộ chúng.
