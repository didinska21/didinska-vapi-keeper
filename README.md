# didinska-vapi-keeper

Setup vAPI Network (kampanye CoConnect Hub) di VPS — hasil analisa REA atas
bundle web `api.vapinetwork.ai` dan paket npm `vapi-network@0.17.0`.
Detail temuan: lihat `REA-FINDINGS.md`.

## Pakai

```bash
git clone https://github.com/didinska21/didinska-vapi-keeper.git
cd didinska-vapi-keeper
chmod +x vapi_setup.sh
./vapi_setup.sh
```

Syarat: Node.js 22+, koneksi internet. Script idempotent — jalan ulang aman,
langkah yang sudah selesai dilewati.

## Alur singkat

1. Script memasang CLI `vapi-network` dan membuat vault wallet lokal.
2. **Langkah manusia (sekali, di browser):** daftar akun vAPI pakai email
   `mr.didinska1@gmail.com` (BUKAN wallet garap — wallet itu nonce 0 di semua
   mainnet, gagal sinyal verifikasi ID), selesaikan setup sampai ID *Ready*
   (username `didinska`), lalu buka link personal CoConnect dari kampanye
   vAPI di Hub dan klik *Connect my CoConnect account*. Script berhenti
   menunggu di titik ini.
3. Script melanjutkan: link mesin sebagai agent (approve di browser, kode
   berlaku 20 menit), install MCP (Claude Code / Codex bila ada), tes search
   gratis, buat agent `researcher` + link.
4. Percobaan run pertama: **berhenti di tembok bayar** — run butuh Compute
   (staking) atau Router balance $1 (USDC). Script TIDAK PERNAH membeli,
   mendanai, stake, atau memanggil API berbayar. Poin `agent_run` (300) hanya
   bisa didapat bila Bos memutuskan membayar $1 itu secara manual.

## Yang didapat dari jalur gratis

- Sign up on vAPI — 100 pts (`account_created`)
- Install vAPI MCP — 100 pts (`agent_connected`)
- Run your first agent — 300 pts — **tertahan tembok $1, lihat di atas**
- Paid Call (500 pts) — sengaja TIDAK disentuh (berbayar)

Verifikasi Hub: sesudah tiap tahap, jalankan verify dari sesi Hub, atau
jalankan script dengan `HUB_JAR=/path/jar.txt ./vapi_setup.sh` bila cookie
jar Hub tersedia di mesin yang sama.

Password vault dibaca interaktif saat script jalan dan tidak pernah disimpan
ke disk/repo.
