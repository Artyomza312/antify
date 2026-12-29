// What only macOS offers the engine: a socket that no other user of this Mac can open, one place where everything that
// happens is waited for without turning in circles, Apple's signs as masks, and the panel that chooses folders.
#import <Cocoa/Cocoa.h>
#include <stdatomic.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <fcntl.h>

typedef struct { uint64_t id; int fd; _Atomic int64_t owed; _Atomic bool shut; } Conn;
@interface Line : NSObject { @public Conn c; dispatch_queue_t out; NSMutableData *in; dispatch_source_t src; }
@end
@implementation Line
@end
// What happened: a message (`data`), or a line that opened (1), closed (2), or that it is time to end (3).
@interface Happening : NSObject { @public uint64_t line; int what; NSData *data; }
@end
@implementation Happening
@end

static NSMutableDictionary<NSNumber *, Line *> *g_lines;
static NSMutableArray<Happening *> *g_news;
static NSLock *g_lock;
static dispatch_queue_t g_q;
static dispatch_source_t g_listen, g_parent, g_term;
static CFRunLoopSourceRef g_bell;
static CFRunLoopRef g_loop;
static NSData *g_now;
static char g_path[104];
static _Atomic bool g_rung;

void be_wake(void) {
    atomic_store(&g_rung, true);
    if (g_bell) { CFRunLoopSourceSignal(g_bell); CFRunLoopWakeUp(g_loop); }
}
static void happen(uint64_t line, int what, NSData *data) {
    Happening *h = [Happening new]; h->line = line; h->what = what; h->data = data;
    [g_lock lock]; [g_news addObject:h]; [g_lock unlock];
    be_wake();
}
static void drop(Line *l) {
    if (atomic_exchange(&l->c.shut, true)) return;
    [g_lock lock]; [g_lines removeObjectForKey:@(l->c.id)]; [g_lock unlock];
    dispatch_source_cancel(l->src);
    shutdown(l->c.fd, SHUT_RDWR);
    happen(l->c.id, 2, nil);
}
static void hear(Line *l) {
    uint8_t b[65536];
    ssize_t n = read(l->c.fd, b, sizeof b);
    if (n <= 0) { if (n < 0 && (errno == EAGAIN || errno == EINTR)) return; drop(l); return; }
    [l->in appendBytes:b length:(NSUInteger)n];
    NSUInteger at = 0;
    while (l->in.length - at >= 4) {
        uint32_t k; memcpy(&k, (const uint8_t *)l->in.bytes + at, 4);
        if (k > 64000000) { drop(l); return; }
        if (l->in.length - at - 4 < k) break;
        // Nothing at all is the wish that it ends.
        if (k == 0) happen(l->c.id, 3, nil);
        else happen(l->c.id, 0, [l->in subdataWithRange:NSMakeRange(at + 4, k)]);
        at += 4 + k;
    }
    if (at) [l->in replaceBytesInRange:NSMakeRange(0, at) withBytes:NULL length:0];
}
static void accept_one(int s) {
    static uint64_t next = 0;
    int fd = accept(s, NULL, NULL);
    if (fd < 0) return;
    uid_t u; gid_t g;
    if (getpeereid(fd, &u, &g) != 0 || u != geteuid()) { close(fd); return; }
    int on = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    Line *l = [Line new]; l->c.id = ++next; l->c.fd = fd; l->in = [NSMutableData new];
    l->out = dispatch_queue_create("line", DISPATCH_QUEUE_SERIAL);
    l->src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, g_q);
    dispatch_source_set_event_handler(l->src, ^{ hear(l); });
    dispatch_queue_t out = l->out;
    dispatch_source_set_cancel_handler(l->src, ^{ dispatch_async(out, ^{ close(fd); }); });
    [g_lock lock]; g_lines[@(l->c.id)] = l; [g_lock unlock];
    happen(l->c.id, 1, nil);
    dispatch_resume(l->src);
}

// ---- the log: one file of at most 256 KB; when it is full its older half goes. What the program says as it dies goes there too.

#define LOG_MOST (256 * 1024)
static int g_log = -1;
static NSLock *g_log_lock;
int32_t be_log_open(const uint8_t *path, uint64_t n) {
    char p[1024];
    if (n >= sizeof p) return 0;
    memcpy(p, path, n); p[n] = 0;
    g_log_lock = [NSLock new];
    g_log = open(p, O_RDWR | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (g_log < 0) return 0;
    fchmod(g_log, 0600);
    dup2(g_log, STDERR_FILENO);
    return 1;
}
void be_log(const uint8_t *line, uint64_t n) {
    if (g_log < 0) return;
    struct timeval t; struct tm at; char head[40];
    gettimeofday(&t, NULL); localtime_r(&t.tv_sec, &at);
    size_t k = strftime(head, sizeof head, "%Y-%m-%d %H:%M:%S", &at);
    k += (size_t)snprintf(head + k, sizeof head - k, ".%03d ", (int)(t.tv_usec / 1000));
    [g_log_lock lock];
    struct stat s;
    if (fstat(g_log, &s) == 0 && s.st_size + (off_t)(k + n + 1) > LOG_MOST) {
        char *b = malloc(LOG_MOST / 2);
        ssize_t got = b ? pread(g_log, b, LOG_MOST / 2, s.st_size - LOG_MOST / 2) : 0;
        char *first = got > 0 ? memchr(b, '\n', (size_t)got) : NULL;
        if (ftruncate(g_log, 0) == 0 && first) (void)!write(g_log, first + 1, (size_t)(b + got - first - 1));
        free(b);
    }
    struct iovec v[3] = { { head, k }, { (void *)line, n }, { "\n", 1 } };
    (void)!writev(g_log, v, 3);
    [g_log_lock unlock];
}

static void bell(void *info) { (void)info; }

// 1: it listens. 0: another engine listens there already. 2: it can't.
int32_t be_start(const uint8_t *path, uint64_t n, int32_t parent) {
    @autoreleasepool {
        g_lines = [NSMutableDictionary new]; g_news = [NSMutableArray new]; g_lock = [NSLock new];
        g_q = dispatch_queue_create("lines", DISPATCH_QUEUE_SERIAL);
        g_loop = CFRunLoopGetCurrent();
        CFRunLoopSourceContext c = { .perform = bell };
        g_bell = CFRunLoopSourceCreate(NULL, 0, &c);
        CFRunLoopAddSource(g_loop, g_bell, kCFRunLoopDefaultMode);
        if (n >= sizeof g_path) return 2;
        memcpy(g_path, path, n); g_path[n] = 0;
        struct sockaddr_un a = { .sun_family = AF_UNIX }; memcpy(a.sun_path, g_path, n + 1);
        int t = socket(AF_UNIX, SOCK_STREAM, 0);
        if (connect(t, (struct sockaddr *)&a, sizeof a) == 0) { close(t); return 0; }
        close(t);
        unlink(g_path);
        int s = socket(AF_UNIX, SOCK_STREAM, 0);
        mode_t was = umask(0177);
        int r = bind(s, (struct sockaddr *)&a, sizeof a);
        umask(was);
        if (r != 0 || listen(s, 16) != 0) return 2;
        g_listen = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)s, 0, g_q);
        dispatch_source_set_event_handler(g_listen, ^{ accept_one(s); });
        dispatch_resume(g_listen);
        // The program that started it is gone: so is the reason to play.
        if (parent > 0) {
            g_parent = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)parent, DISPATCH_PROC_EXIT, g_q);
            dispatch_source_set_event_handler(g_parent, ^{ happen(0, 3, nil); });
            dispatch_resume(g_parent);
            if (kill(parent, 0) != 0) happen(0, 3, nil);
        }
        signal(SIGTERM, SIG_IGN); signal(SIGHUP, SIG_IGN); signal(SIGINT, SIG_IGN);
        g_term = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, g_q);
        dispatch_source_set_event_handler(g_term, ^{ happen(0, 3, nil); });
        dispatch_resume(g_term);
        return 1;
    }
}
void be_stop(void) { if (g_path[0]) unlink(g_path); }

// Waits until something happens, `be_wake` was called or the time is over. Answers what: 0 nothing more, 1 a line opened, 2 it
// closed, 3 the end, 4 a message of `size` bytes for `be_take`.
int32_t be_next(uint64_t wait_ms, uint64_t *line, uint64_t *size) {
    @autoreleasepool {
        for (int turn = 0; turn < 2; turn++) {
            [g_lock lock];
            Happening *h = g_news.firstObject;
            if (h) [g_news removeObjectAtIndex:0];
            [g_lock unlock];
            if (h) {
                *line = h->line; g_now = h->data; *size = h->data.length;
                return h->what ? h->what : 4;
            }
            if (turn || wait_ms == 0 || atomic_exchange(&g_rung, false)) return 0;
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, (double)wait_ms / 1000.0, true);
            atomic_store(&g_rung, false);
        }
        return 0;
    }
}
void be_take(uint8_t *out, uint64_t n) { if (g_now && n == g_now.length) memcpy(out, g_now.bytes, n); g_now = nil; }

void be_send(uint64_t line, const uint8_t *p, uint64_t n) {
    @autoreleasepool {
        [g_lock lock]; Line *l = g_lines[@(line)]; [g_lock unlock];
        if (!l) return;
        uint32_t k = (uint32_t)n;
        NSMutableData *d = [NSMutableData dataWithCapacity:n + 4];
        [d appendBytes:&k length:4]; [d appendBytes:p length:n];
        // Someone who doesn't read any more is let go.
        if (atomic_fetch_add(&l->c.owed, (int64_t)d.length) > 128000000) { dispatch_async(g_q, ^{ drop(l); }); return; }
        dispatch_async(l->out, ^{
            const uint8_t *b = d.bytes; size_t left = d.length;
            while (left && !atomic_load(&l->c.shut)) {
                ssize_t w = write(l->c.fd, b, left);
                if (w < 0 && errno == EINTR) continue;
                if (w <= 0) { dispatch_async(g_q, ^{ drop(l); }); break; }
                b += w; left -= (size_t)w;
            }
            atomic_fetch_sub(&l->c.owed, (int64_t)d.length);
        });
    }
}

// An SF Symbol as the window toolkit draws it (mac/metal_mac.m), only its opacity. 0 when there is none of that name.
int32_t be_sign(const uint8_t *name, uint64_t nn, uint32_t size16, uint32_t weight, uint32_t w, uint32_t h, float scale, uint8_t *out, uint64_t room) {
    @autoreleasepool {
        if (!w || !h || w > 128 || h > 128 || room < (uint64_t)w * h) return 0;
        NSString *s = [[NSString alloc] initWithBytes:name length:nn encoding:NSUTF8StringEncoding];
        NSImage *base = s ? [NSImage imageWithSystemSymbolName:s accessibilityDescription:nil] : nil;
        if (!base) return 0;
        NSFontWeight nw = weight == 1 ? NSFontWeightMedium : weight == 2 ? NSFontWeightSemibold : weight >= 3 ? NSFontWeightBold : NSFontWeightRegular;
        double pt = size16 ? size16 / 16.0 : h / scale * 0.82;
        NSImage *img = [base imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:pt weight:nw]] ?: base;
        NSMutableData *px = [NSMutableData dataWithLength:(NSUInteger)w * h * 4];
        uint8_t *b = px.mutableBytes;
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(b, w, h, 8, w * 4, cs, (CGBitmapInfo)(kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst));
        CGColorSpaceRelease(cs);
        if (!ctx) return 0;
        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
        NSGraphicsContext *prev = NSGraphicsContext.currentContext;
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
        NSSize z = img.size;
        double sc = fmin(fmin(w * 0.92 / z.width, h * 0.92 / z.height), size16 ? scale : 1e9), dw = z.width * sc, dh = z.height * sc;
        [img drawInRect:NSMakeRect((w - dw) / 2, (h - dh) / 2, dw, dh) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
        NSGraphicsContext.currentContext = prev;
        CGContextRelease(ctx);
        // In the middle by its ink, not by its box.
        int x0 = (int)w, y0 = (int)h, x1 = -1, y1 = -1;
        for (int y = 0; y < (int)h; y++) for (int x = 0; x < (int)w; x++) if (b[(y * (int)w + x) * 4 + 3] > 16) { x0 = MIN(x0, x); x1 = MAX(x1, x); y0 = MIN(y0, y); y1 = MAX(y1, y); }
        int sx = x1 < 0 ? 0 : ((int)w - 1 - x0 - x1) / 2, sy = y1 < 0 ? 0 : ((int)h - 1 - y0 - y1) / 2;
        memset(out, 0, (size_t)w * h);
        for (int y = 0; y < (int)h; y++) for (int x = 0; x < (int)w; x++) {
            int X = x + sx, Y = y + sy;
            if (X >= 0 && Y >= 0 && X < (int)w && Y < (int)h) out[Y * (int)w + X] = b[(y * (int)w + x) * 4 + 3];
        }
        return 1;
    }
}

// ---- the media keys, and the other Bloodify (both in app/bloodify/mac/bloodify.m, which calls back here)

void bl_hook(void (*f)(void));
void bl_media(void);
void bl_hear_others(void (*f)(void));
static _Atomic bool g_other;
static void other_began(void) { atomic_store(&g_other, true); be_wake(); }
void be_media(void) { bl_hook(be_wake); bl_media(); }
void be_hear_others(void) { bl_hear_others(other_began); }
int32_t be_other(void) { return atomic_exchange(&g_other, false); }

// Folders with songs, chosen in a panel of macOS; each comes back over `be_folder`.
static NSMutableArray<NSString *> *g_folders;
void be_choose(void) {
    if (!g_folders) g_folders = [NSMutableArray new];
    [NSApplication sharedApplication];
    NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseDirectories = YES; p.canChooseFiles = NO; p.allowsMultipleSelection = YES;
    p.prompt = @"Add"; p.message = @"Choose folders with songs for Bloodify";
    [NSApp activateIgnoringOtherApps:YES];
    if ([p runModal] == NSModalResponseOK) for (NSURL *u in p.URLs) if (u.path) [g_folders addObject:u.path];
}
uint64_t be_folder(uint8_t *out, uint64_t room) {
    NSString *s = g_folders.firstObject;
    if (!s) return 0;
    [g_folders removeObjectAtIndex:0];
    const char *u = s.UTF8String; uint64_t n = strlen(u);
    if (n > room) return 0;
    memcpy(out, u, n);
    return n;
}
