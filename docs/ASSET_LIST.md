# Daftar Aset Clanquest

Status per baris: **[x]** sudah jadi, **[!]** perlu digambar ulang, **[ ]** belum dibuat.
Ringkas: 21 sudah + 9 kelompok lama di bagian K, 0 gambar ulang, 89 belum. (Diperbarui 2026-12-02.)

Skala game: **tile 32 px**, villager tingginya **±45 px**. Kamu yang menggambar dan
menganimasikan semuanya; Claude cuma memasukkan file ke game dan menulis kodenya, **tanpa
mengolah gambar**. Jadi file harus langsung siap pakai:

- **PNG transparan asli.** Bukan kotak-kotak abu-abu yang tergambar, bukan warna latar.
- **Ukuran persis ukuran game, 1 pixel = 1 pixel art.** Jangan diperbesar (bukan 4× atau
  dari gambar Gemini resolusi tinggi). Ukuran per aset ada di daftar di bawah.
- **Animasi = satu strip horizontal.** Semua frame sama lebar dan tinggi, berjejer dari kiri
  ke kanan tanpa jarak. Sebutkan jeda antar frame (ms), atau pakai default 120 ms.
- **Satu aset per file.** Nama file huruf kecil pakai garis bawah, misalnya `cow_walk.png`.
- Cahaya dari **kiri atas**. Tampak **atas-depan** (seperti mockup map kamu).
- Hewan dan serigala menghadap **kanan** (game membalik sendiri untuk arah kiri).
- Minta Gemini pakai **latar polos magenta (#FF00FF)**, jangan "transparan" (dia melukis
  kotak-kotak palsu yang sering nyaru sama warna objek).
- Taruh file di folder `~/Games/arcane-clanfolk/art/incoming/`, lalu bilang ke Claude.

Yang sudah jadi (tidak perlu dibuat lagi): props pohon/semak/batu, serigala (diam, jalan,
lari, terjang), sapi, domba, rusa, 8 material, 9 bedroll, alat-alat dasar, 14 karakter jadi,
8 badan villager (A1-A8), wortel liar, ikon gandum, hati, biji wortel, karung biji gandum,
4 tahap wortel, gandum tahap 1-3.

## A. Villager berlapis (wajib satu kanvas 32×48, posisi kaki sama persis)

Semua lapisan di kelompok ini digambar di **kanvas 32×48 yang sama**, kaki di baris bawah
yang sama, kepala di posisi yang sama, supaya bisa ditumpuk tanpa digeser.

**Ini juga katalog kosmetik shop** (src/shared/Config/CosmeticsConfig.luau). Aturannya:
- Rambut, baju, topi, dan aksesori masing-masing **1 file PNG 32×48**. Selain gambarnya,
  semua bagian kanvas transparan.
- Rambut **tidak menutupi muka**: mata dan wajah dari badan harus tetap kelihatan.
- Taruh di `art/characters/layers/hair|outfit|head|accessory/`, nama file sama dengan kolom
  `Art` di config (misal `hair_04.png`, `straw_hat.png`).
- Versi untuk umur lain diberi akhiran `@baby`, `@child`, `@teen`, `@male`, `@female`
  (misal `hair_04@child.png`). Kalau tidak ada, file biasa dipakai untuk semua badan.
- Selama gambar kosmetik belum di kanvas 32×48, shop menulis "Coming soon" dan villager
  tetap pakai gambar utuh yang lama. Potongan lama di folder layers (rambut 23-29 px,
  jubah, tudung) belum bisa dipakai karena ukurannya beda dan menutupi muka.

[x] 1. Badan cowok, kulit terang  (sudah jadi)
[x] 2. Badan cowok, kulit sawo matang  (sudah jadi)
[x] 3. Badan cowok, kulit cokelat  (sudah jadi)
[x] 4. Badan cowok, kulit gelap  (sudah jadi)
[x] 5. Badan cewek, kulit terang  (sudah jadi)
[x] 6. Badan cewek, kulit sawo matang  (sudah jadi)
[x] 7. Badan cewek, kulit cokelat  (sudah jadi)
[x] 8. Badan cewek, kulit gelap  (sudah jadi)
[ ] 9. Rambut pendek berantakan (1 file, kanvas 32×48)
[ ] 10. Rambut pendek rapi
[ ] 11. Rambut cepak
[ ] 12. Rambut ikat kuda
[ ] 13. Rambut panjang lurus
[ ] 14. Rambut kepang
[ ] 15. Rambut cepol
[ ] 16. Rambut keriting
[ ] 17. Baju dasar villager cowok (tunik polos, tanpa kepala)
[ ] 18. Baju dasar villager cewek
[ ] 19. Baju penebang (lumberjack)
[ ] 20. Baju penambang
[ ] 21. Baju petani (overall)
[ ] 22. Baju koki
[ ] 23. Jubah Pyromancer
[ ] 24. Jubah Cryomancer
[ ] 25. Jubah Biomancer
[ ] 26. Jubah Geomancer
[ ] 27. Jubah Alkemis
[ ] 28. Baju penjaga (Guard), armor kulit
[ ] 29. Topi jerami
[ ] 30. Helm tambang (dengan lampu)
[ ] 31. Topi koki
[ ] 32. Tudung Pyromancer
[ ] 33. Tudung Cryomancer
[ ] 34. Tudung Biomancer
[ ] 35. Badan cowok, animasi jalan 4 frame (kanvas sama, menghadap kanan)
[ ] 36. Badan cewek, animasi jalan 4 frame
[ ] 37. Badan cowok, animasi kerja/ayun 3 frame (dipakai untuk menebang, menambang, memukul)
[ ] 38. Badan cewek, animasi kerja/ayun 3 frame

### A2. Badan umur lain (kanvas 32×48 yang sama, kaki di baris bawah yang sama)

Nama file: `art/characters/layers/body/<umur>_<kulit>.png`, umur = baby, child, teen;
kulit = light, tan, brown, dark. Sebelum ada gambarnya, game memakai badan dewasa yang
dikecilkan (bayi 55%, anak 72%, remaja 88%).

[ ] 120. Badan bayi, 4 warna kulit (baby_light, baby_tan, baby_brown, baby_dark)
[ ] 121. Badan anak, 4 warna kulit (child_...)
[ ] 122. Badan remaja, 4 warna kulit (teen_...)
[ ] 123. Rambut dan baju versi anak/bayi untuk kosmetik gratis: hair_01..04@child,
      villager_tunic@child, villager_tunic@baby (yang lain menyusul sesuai yang dijual)

## B. Alat di tangan (sekitar 10-24 px, gagang di kiri bawah)

[x] 39. Kapak kayu (versi awal sebelum riset)  (sudah jadi, 2026-12-02)
[x] 40. Kapak batu  (sudah jadi, 2026-12-02)
[x] 41. Beliung (pickaxe) batu  (sudah jadi, 2026-12-02)
[x] 42. Sabit (bilah abu-abu jelas, jangan mirip background)  (sudah jadi, 2026-12-02)
[x] 43. Cangkul  (sudah jadi, 2026-12-02)
[x] 44. Tombak  (sudah jadi)
[x] 45. Busur  (sudah jadi)
[x] 46. Tongkat Geomancer  (sudah jadi, 2026-12-02)
[x] 47. Pancingan  (sudah jadi, 2026-12-02)
[x] 48. Wajan / spatula koki  (sudah jadi, 2026-12-02)

## C. Tanah dan medan (tile 32×32, bisa disambung tanpa garis)

[ ] 49. Rumput, 3 variasi
[ ] 50. Rumput kering, 2 variasi
[ ] 51. Tanah jalan setapak, set sambungan (lurus, belok, ujung, persimpangan)
[ ] 52. Pasir pantai, 2 variasi
[ ] 53. Air laut, 4 frame animasi
[ ] 54. Air sungai, 4 frame animasi
[ ] 55. Tepi air (rumput ke air dan pasir ke air), set sambungan
[ ] 56. Tebing batu bagian atas
[ ] 57. Tebing batu bagian depan (dinding)
[ ] 58. Tebing batu bagian sudut, set sambungan
[ ] 59. Kerikil / batu kecil di tanah, 2 variasi
[ ] 60. Tanah ladang (sudah dicangkul, kering dan basah)

## D. Bangunan (skala 32 px, lebar 1-3 tile)

[x] 61. Tenda kain  (sudah jadi, 2026-12-02)
[!] 62. Api unggun, 4 frame animasi api  (1 frame diam sudah dipakai; masih perlu 4 frame api bergerak)
[ ] 63. Tempat tidur (sederhana)
[ ] 64. Sumur
[ ] 65. Pagar / tembok kayu (set sambungan: lurus, sudut, ujung)
[ ] 66. Tembok batu (set sambungan)
[ ] 67. Meja kerja (Workbench)
[ ] 68. Meja riset (Research Table)
[ ] 69. Tungku batu (Stone Hearth)
[ ] 70. Rak pengering (Drying Rack)
[ ] 71. Tanur (Kiln)
[ ] 72. Altar Arcane
[ ] 73. Pos dagang (Trade Post)
[x] 74. Peti penyimpanan (Chest)  (sudah jadi, 2026-12-02)
[ ] 75. Penanda tempat penyimpanan (Stockpile)

## E. Sumber daya di map

[ ] 76. Kristal mana (node yang bisa ditambang)
[ ] 77. Deposit tanah liat
[ ] 78. Alang-alang / rumput air (reeds)
[ ] 79. Tunggul pohon (sisa setelah ditebang)
[ ] 80. Semak beri yang sudah dipetik (tanpa buah)
[ ] 81. Urat bijih besi (untuk tambang nanti)

## F. Hewan (menghadap kanan)

[x] 82. Sapi  (sudah jadi)
[ ] 83. Kambing: diam + jalan 4 frame (hewan beda dari domba; domba sudah jadi, lihat #115)
[x] 84. Rusa  (sudah jadi)
[ ] 85. Kelinci: diam + lompat 4 frame
[ ] 86. Serigala tumbang / kabur (2-3 frame), melengkapi animasi serigala
[ ] 87. Ayam: diam + jalan 4 frame

## G. Ikon item baru (32×32)

[ ] 88. Kulit mentah sapi / kambing (beda dari kulit yang sudah ada kalau perlu)
[ ] 89. Botol air kulit (Waterskin) penuh
[ ] 90. Daging mentah sapi
[ ] 91. Susu
[ ] 92. Bijih besi
[ ] 93. Batangan besi
[ ] 94. Arang

## H. UI dan efek

[ ] 95. Ikon kebutuhan: haus, lapar, ngantuk, dingin (4 ikon kecil 12×12)
[ ] 96. Lencana level villager (angka 1-20, bentuk perisai kecil)
[ ] 97. Banner notifikasi "naik kelas" (latar dekoratif tanpa teks)
[ ] 98. Ikon kelas: Pyromancer, Cryomancer, Biomancer, Geomancer, Koki, Penjaga (6 ikon)
[ ] 99. Efek percikan saat menebang / menambang (3 frame)
[ ] 100. Efek cahaya api unggun di malam hari (lingkaran cahaya bertingkat)

## Prioritas kalau mau bertahap

1. **A9-A38** (villager berlapis; A1-A8 badan sudah jadi): paling penting, karena sistem kelas, skin, dan
   monetisasi bergantung ke sini.
2. **C49-C60** (tanah dan medan): ini yang bikin map tidak monoton.
3. **D61-D75** (bangunan): bangunan sekarang masih art lama skala 16 px.
4. Sisanya mengikuti fitur yang sedang dikerjakan.

## I. Tambahan

[x] 101. Gandum liar di map  (sudah jadi; batangnya agak putus-putus, boleh dipertebal kalau mau)
[x] 102. Wortel liar di map  (sudah jadi)
[x] 103. Ikon gandum  (sudah jadi)
[x] 104. Penanda hewan jinak (hati)  (sudah jadi)

## J. Farming

[x] 105. Ikon biji wortel  (sudah jadi)
[x] 106. Ikon karung biji gandum  (sudah jadi)
[x] 107. Wortel tahap 1-4 (biji, tunas, tumbuh, siap panen)  (sudah jadi)
[x] 108. Gandum tahap 1-3  (sudah jadi)
[x] 109. Gandum tahap 4 (siap panen)  (sudah jadi; dari versi latar magenta)
[ ] 110. Petak ladang dicangkul (tile 32×32 tanah gelap bergaris), kering dan basah

## K. Sudah jadi sebelumnya (dicatat supaya bisa dilacak)

[x] 111. Props: pinus, pinus muda, oak, batu besar, tumpukan batu, semak beri, pakis, rumput kering, semak bunga (9)
[x] 112. Serigala: diam, jalan, lari, terjang
[x] 113. Sapi: diam, makan rumput, jalan, lari, rebahan
[x] 114. Rusa: diam, makan rumput, waspada, jalan, lari, kaget
[x] 115. Domba: diam, makan rumput, jalan, lari, diam sesudah dicukur
[x] 116. Material: rumput kering, tali, kulit mentah, serat, isian, papan, kain, tali kulit (8)
[x] 117. Bedroll: 5 terhampar + 4 tergulung/terlipat (9)
[x] 118. Alat: pedang kayu, pedang batu, busur, tombak, tongkat api, tongkat es, tongkat daun, tongkat sulur, penyiram (9)
[x] 119. Karakter jadi: villager, penebang, penambang, petani, koki (cowok + cewek), 4 kelas mage (14)

