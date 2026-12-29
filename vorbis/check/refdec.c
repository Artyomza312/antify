// Decodes a song with libvorbisfile, to compare with: refdec SONG.ogg OUT.f32
#include <stdio.h>
#include <vorbis/vorbisfile.h>

int main(int argc, char **argv) {
  OggVorbis_File f;
  if (argc < 3 || ov_fopen(argv[1], &f)) return 1;
  FILE *out = fopen(argv[2], "wb");
  int link = 0;
  float **pcm;
  long n;
  while ((n = ov_read_float(&f, &pcm, 4096, &link)) != 0) {
    if (n == OV_HOLE) continue;
    if (n < 0) return 1;
    int channels = ov_info(&f, link)->channels;
    for (long i = 0; i < n; i++)
      for (int c = 0; c < channels; c++) fwrite(&pcm[c][i], 4, 1, out);
  }
  return fclose(out);
}
