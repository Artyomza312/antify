// Encodes raw f32 with libvorbis: refenc IN.f32 OUT.ogg RATE CHANNELS HOW
// HOW is a quality from -1 to 10, or above that kbit/s, held tight with an `m` after it.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vorbis/vorbisenc.h>

static FILE *out;

static void put(ogg_page *g) {
  fwrite(g->header, 1, g->header_len, out);
  fwrite(g->body, 1, g->body_len, out);
}

int main(int argc, char **argv) {
  if (argc < 6) return 1;
  FILE *in = fopen(argv[1], "rb");
  long rate = atol(argv[3]);
  int channels = atoi(argv[4]);
  float how = atof(argv[5]);
  long bits = how * 1000;
  int tight = strchr(argv[5], 'm') != 0;
  vorbis_info vi;
  vorbis_info_init(&vi);
  int bad = how <= 10 ? vorbis_encode_init_vbr(&vi, channels, rate, how / 10)
                      : vorbis_encode_init(&vi, channels, rate, tight ? bits : -1, bits, tight ? bits : -1);
  if (bad) return 1;
  out = fopen(argv[2], "wb");
  vorbis_comment vc;
  vorbis_comment_init(&vc);
  vorbis_comment_add_tag(&vc, "TITLE", "t\xc3\xa9st");
  vorbis_dsp_state vd;
  vorbis_block vb;
  vorbis_analysis_init(&vd, &vi);
  vorbis_block_init(&vd, &vb);
  ogg_stream_state os;
  ogg_stream_init(&os, 77);
  ogg_packet head[3], op;
  ogg_page og;
  vorbis_analysis_headerout(&vd, &vc, &head[0], &head[1], &head[2]);
  for (int i = 0; i < 3; i++) ogg_stream_packetin(&os, &head[i]);
  while (ogg_stream_flush(&os, &og)) put(&og);
  static float buf[1024 * 16];
  long n;
  do {
    n = fread(buf, 4 * channels, 1024, in);
    if (n > 0) {
      float **pcm = vorbis_analysis_buffer(&vd, n);
      for (long i = 0; i < n; i++)
        for (int c = 0; c < channels; c++) pcm[c][i] = buf[i * channels + c];
    }
    vorbis_analysis_wrote(&vd, n);
    while (vorbis_analysis_blockout(&vd, &vb) == 1) {
      vorbis_analysis(&vb, 0);
      vorbis_bitrate_addblock(&vb);
      while (vorbis_bitrate_flushpacket(&vd, &op)) {
        ogg_stream_packetin(&os, &op);
        while (ogg_stream_pageout(&os, &og)) put(&og);
      }
    }
  } while (n > 0);
  while (ogg_stream_flush(&os, &og)) put(&og);
  return fclose(out);
}
