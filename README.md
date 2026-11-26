# 24/7 Live Stream — Koyeb free container (no card, no PC)

## Kya chahiye (sab free, koi card nahi)
1. **GitHub account** (free) — code + video links yahi se jayenge
2. **Koyeb account** (koyeb.com, GitHub se signup, no card) — free instance:
   0.1 vCPU, 512 MB RAM, 2 GB disk. ffmpeg `-c copy` ko CPU lagbhag zero
   chahiye, isliye kaafi hai.
3. **UptimeRobot account** (free) — har 5 minute me health ping, taaki
   Koyeb ka free instance "idle" hoke so na jaye (1 ghante bina traffic ke
   scale-to-zero ho jata hai).
4. **YouTube stream key** (kal 27 Nov, 15:33 ke baad Studio se).

## Deploy steps
1. GitHub pe repo banao (e.g. `sleep-live`), is folder ki 2 files daalo:
   `Dockerfile` + `entrypoint.sh`.
2. Dono MP4 ko GitHub Release assets ke roop me upload karo (repo →
   Releases → Draft a new release → video files attach karo). Release
   asset ke download links note karo — ye `VIDEO1_URL` / `VIDEO2_URL` hain.
   (Seedha repo me commit mat karo — GitHub 100 MB se badi file allow
   nahi karta.)
3. Koyeb dashboard → Create Service → Web Service → GitHub repo select karo.
   - Instance: **Free / Eco (Nano)**
   - Region: Frankfurt (free tier wahi milta hai)
   - Port: 8000 (Dockerfile `PORT` env pe health server chalata hai)
   - Env vars set karo (kabhi commit mat karna):
     - `STREAM_KEY` = YouTube stream key
     - `VIDEO1_URL` = video 1 ka Release download link
     - `VIDEO2_URL` = video 2 ka Release download link
   - Deploy dabao. Pehli baar videos download hone me 2-3 minute lagenge,
     phir stream start.
4. UptimeRobot → Add Monitor → HTTP(s) → URL:
   `https://<tumhara-app>.koyeb.app/` → interval 5 minutes.
   Ye ping instance ko jagaye rakhta hai.
5. YouTube Studio → Go live me dekho — stream "Live" dikhna chahiye.

## Kaise kaam karta hai
- Container dono videos ko baari-baari loop karta hai (video 1 → video 2 → ...)
- Har 11 ghante me ffmpeg khud restart hota hai (12h se chhota session =
  watch hours count hote rahte hain)
- Koyeb free instance ka koi persistent disk nahi — container restart ho to
  videos dobara download hote hain (2-3 min gap)

## Sachai / risks (padhna zaroori)
- **Bandwidth cap confirm nahi hai.** 5 Mbps 24/7 = ~1.6 TB/month upload.
  Koyeb free tier ka egress limit publicly clear nahi hai. Card file pe
  nahi hai, isliye bill aane ka risk nahi — worst case stream ruk jayega
  ya slow ho jayega, paise nahi katenge.
- Koyeb free tier ke rules badal sakta hai (Mistral AI ne Feb 2026 me
  acquire kiya hai). Agar band ho jaye to Termux (phone) wala rasta backup hai.
- Container crash/restart pe 2-5 minute ka gap aata hai; YouTube same
  stream key pe wapas connect ho jata hai.
- Ye sabse technical free rasta hai. Agar ye heavy lage to Termux (phone)
  wala simpler hai — wo pehle se ready hai.
