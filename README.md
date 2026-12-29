# BandNav

App iPhone yang menghantar arahan selekoh ke Xiaomi Smart Band 9 Active.

Tampal pautan Google Maps, tekan **Mula**, dan ikut peta langsung pada iPhone atau kunci telefon. Band bergetar dan memaparkan contohnya `KIRI 200 m` / `Jalan Abdullah`.

**Status:** peta langsung dan arahan selekoh lulus ujian dalam simulator iPhone, termasuk laluan di Semenanjung, Sabah dan Sarawak. App belum diuji pada iPhone sebenar atau semasa perjalanan sebenar.

## Cara ia berfungsi

- App mengira laluan sendiri dan mengikut GPS telefon. iOS tidak membenarkan app membaca arahan daripada app Google Maps.
- Setiap arahan ialah notifikasi iPhone biasa. Mi Fitness dan iOS meneruskannya ke band.
- Laluan dikira oleh Apple Maps (tiada kunci, tiada kos) atau oleh Google, jika anda masukkan kunci Google Routes API dalam Tetapan.
- Amaran keluar pada 500 m, 200 m dan kira-kira 5 saat sebelum selekoh. Jika tersasar, laluan dikira semula.

## 1. Pastikan band menerima notifikasi

Dalam Mi Fitness: **Device > Notifications and calls > App notifications**, hidupkan notifikasi app. Hantar satu mesej WhatsApp kepada diri sendiri. Jika mesej itu tidak muncul di band, selesaikan dahulu; BandNav menggunakan laluan yang sama.

## 2. Bina IPA (tanpa Mac)

1. Muat naik folder `bandnav` ini ke repositori GitHub.
2. Buka tab **Actions > Build IPA** dan tunggu ia selesai.
3. Muat turun **BandNav-ipa** dan ekstrak `BandNav.ipa`.

Pada repositori peribadi, binaan macOS menggunakan kuota minit GitHub Actions lebih cepat daripada Linux.

## 3. Pasang pada iPhone

1. Pasang iTunes dan iCloud dari laman Apple (bukan Microsoft Store), kemudian Sideloadly dari sideloadly.io.
2. Sambung iPhone dengan kabel, buka `BandNav.ipa` dalam Sideloadly, dan tekan Start.
3. Di iPhone, hidupkan **Settings > Privacy & Security > Developer Mode**.
4. Percayai profil anda di **Settings > General > VPN & Device Management**.

Dengan Apple ID percuma, app tamat tempoh selepas 7 hari dan perlu dipasang semula melalui Sideloadly.

## 4. Guna

1. Tekan **Uji band** dan kunci telefon. Notifikasi ujian patut sampai dalam 5 saat.
2. Dalam Google Maps, buka tempat, tekan **Share > Copy**.
3. Dalam BandNav, tekan **Tampal dari Google Maps**, **Cari laluan**, semak destinasi, dan tekan **Mula**.

Jika band senyap: hidupkan app BandNav dalam senarai notifikasi Mi Fitness, dan matikan Focus / Do Not Disturb pada telefon dan band.

### Terus dari butang Share (pilihan)

Dalam app Shortcuts, buat pintasan yang menerima **URLs** dari Share Sheet, dengan dua tindakan: **URL Encode**, kemudian **Open URLs** dengan `bandnav://go?link=` diikuti hasil encode.

## Guna laluan Google (pilihan)

Hidupkan **Routes API** dalam Google Cloud, buat kunci, dan masukkannya dalam Tetapan BandNav. Hadkan kunci itu kepada Routes API dan kepada Bundle ID yang tertera dalam Tetapan, dan tetapkan had kuota kerana Google boleh mengenakan caj. Mod motosikal hanya berbeza daripada kereta apabila laluan Google digunakan.

## Had

- Peta langsung hanya pada iPhone. Band menerima teks sahaja.
- Peta tidak dipaparkan apabila laluan Google digunakan, kerana terma Google tidak membenarkan laluannya dilukis pada peta Apple.
- Laluan mungkin berbeza daripada yang dipaparkan dalam app Google Maps.
- Lihat band hanya apabila selamat.
