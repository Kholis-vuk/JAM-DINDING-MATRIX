// data karakter untuk MD_Parola: [lebar, kolom0, kolom1, ...] (bit0 = baris atas)
uint8_t emojiData[N_EMOJI][9];

void buildEmojiFont() {
  for (uint8_t i = 0; i < N_EMOJI; i++) {
    uint8_t w = strlen(EMOJIS[i].rows[0]);
    if (w > 8) w = 8;
    emojiData[i][0] = w;
    for (uint8_t c = 0; c < w; c++) {
      uint8_t col = 0;
      for (uint8_t r = 0; r < 8; r++)
        if (c < strlen(EMOJIS[i].rows[r]) && EMOJIS[i].rows[r][c] == 'X') col |= (1 << r);
      emojiData[i][c + 1] = col;
    }
  }
}

// Ubah ":nama:" menjadi kode emoji. Teks lain disalin apa adanya.
void expandEmoji(const char *src, char *dst, size_t n) {
  size_t o = 0;
  while (*src && o + 1 < n) {
    if (*src == ':') {
      const char *end = strchr(src + 1, ':');
      if (end && end - src - 1 > 0 && end - src - 1 <= 10) {
        size_t len = end - src - 1;
        int found = -1;
        for (uint8_t i = 0; i < N_EMOJI; i++)
          if (strlen(EMOJIS[i].name) == len && strncmp(src + 1, EMOJIS[i].name, len) == 0) { found = i; break; }
        if (found >= 0) {
          dst[o++] = (char)(EMOJI_BASE + found);
          src = end + 1;
          continue;
        }
      }
    }
    dst[o++] = *src++;
  }
  dst[o] = 0;
}
