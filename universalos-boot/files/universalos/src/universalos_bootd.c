#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pwd.h>
#include <signal.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <drm/drm.h>
#include <drm/drm_mode.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

#define MODE_CACHE_PATH "/var/lib/tacit-boot/mode.bin"
#define MODE_CACHE_MAGIC 0x4d425431u /* "1TBM" */

typedef struct {
    void*    map;
    uint32_t width;
    uint32_t height;
    uint32_t pitch;
} frame_buf_t;

typedef struct {
    uint32_t     width;
    uint32_t     height;
    const void*  pixels;
} ground_img_t;

typedef struct {
    uint32_t        fd;
    uint32_t        conn_id;
    uint32_t        crtc_id;
    drmModeModeInfo mode;
    uint32_t        atomic_ok;
    uint32_t        plane_id;
    uint32_t        mode_blob_id;
    uint32_t        ctm_blob_id;
    uint32_t        prop_conn_crtc;
    uint32_t        prop_conn_link;
    uint32_t        prop_crtc_active;
    uint32_t        prop_crtc_mode;
    uint32_t        prop_crtc_vrr;
    uint32_t        prop_crtc_ctm;
    uint32_t        prop_plane_fb;
    uint32_t        prop_plane_crtc;
    uint32_t        prop_plane_src_x;
    uint32_t        prop_plane_src_y;
    uint32_t        prop_plane_src_w;
    uint32_t        prop_plane_src_h;
    uint32_t        prop_plane_crtc_x;
    uint32_t        prop_plane_crtc_y;
    uint32_t        prop_plane_crtc_w;
    uint32_t        prop_plane_crtc_h;
} boot_drm_ctx_t;

typedef struct {
    uint32_t handle;
    uint32_t fb_id;
    uint32_t pitch;
    uint64_t size;
    void*    map;
} dumb_fb_t;

typedef struct {
    uint32_t        magic;
    uint32_t        conn_id;
    uint32_t        crtc_id;
    drmModeModeInfo mode;
    uint32_t        reserved;
} mode_cache_t;

static volatile sig_atomic_t g_drop_master = 0;
static volatile sig_atomic_t g_exit_req    = 0;
static int                   g_verbose     = 0;
static uid_t                 g_owner_uid   = (uid_t)-1;
static char                  g_ground_buf[PATH_MAX];
static char                  g_theme_buf[PATH_MAX];
static const char*           g_ground_path = NULL;
static const char*           g_theme_path  = NULL;
static uint8_t               g_bg_r = 0, g_bg_g = 0, g_bg_b = 0;
static uint8_t               g_ac_r = 0, g_ac_g = 0, g_ac_b = 0;
static char                  g_bl_path[PATH_MAX];
static int                   g_saved_bl    = -1;
static int                   g_drm_rejects = 0;

static void on_sigusr1(int sig) {
    (void)sig;
    g_drop_master = 1;
}

static void on_sigterm(int sig) {
    (void)sig;
    g_exit_req = 1;
}

static void vlog(const char* fmt, ...) {
    if (!g_verbose)
        return;
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
}

static void ilog(const char* fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
}

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000u + (uint64_t)ts.tv_nsec / 1000000u;
}

static void sleep_ms(uint64_t ms) {
    struct timespec ts = {
        .tv_sec  = (time_t)(ms / 1000u),
        .tv_nsec = (long)((ms % 1000u) * 1000000u),
    };
    nanosleep(&ts, NULL);
}

static int open_owned_file(const char* path, struct stat* st) {
    if (!path) {
        errno = ENOENT;
        return -1;
    }
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0)
        return -1;
    if (fstat(fd, st) == 0 && S_ISREG(st->st_mode)) {
        if (g_owner_uid == (uid_t)-1 || st->st_uid == g_owner_uid)
            return fd;
    }
    close(fd);
    errno = EPERM;
    return -1;
}

static void fill_solid(const frame_buf_t* fb, uint8_t r, uint8_t g, uint8_t b) {
    if (!fb->map || !fb->height)
        return;
    uint32_t px = ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
    for (uint32_t y = 0; y < fb->height; ++y) {
        uint32_t* row = (uint32_t*)((char*)fb->map + (size_t)y * fb->pitch);
        for (uint32_t x = 0; x < fb->width; ++x)
            row[x] = px;
    }
}

static void draw_ground(const frame_buf_t* fb, const ground_img_t* img) {
    if (!img->pixels) {
        fill_solid(fb, g_bg_r, g_bg_g, g_bg_b);
        return;
    }
    if (img->width == fb->width && img->height == fb->height) {
        for (uint32_t y = 0; y < fb->height; ++y) {
            memcpy((char*)fb->map + (size_t)y * fb->pitch,
                   (const char*)img->pixels + (size_t)y * img->width * 4u,
                   (size_t)fb->width * 4u);
        }
        return;
    }
    ilog("tacit-bootd: ground is %ux%u for a %ux%u frame, centred crop",
         img->width, img->height, fb->width, fb->height);
    fill_solid(fb, g_bg_r, g_bg_g, g_bg_b);
    uint32_t cw = img->width < fb->width ? img->width : fb->width;
    uint32_t ch = img->height < fb->height ? img->height : fb->height;
    uint32_t sx = (img->width - cw) / 2u;
    uint32_t sy = (img->height - ch) / 2u;
    uint32_t dx = (fb->width - cw) / 2u;
    uint32_t dy = (fb->height - ch) / 2u;
    for (uint32_t y = 0; y < ch; ++y) {
        memcpy((char*)fb->map + (size_t)(dy + y) * fb->pitch + (size_t)dx * 4u,
               (const char*)img->pixels + ((size_t)(sy + y) * img->width + sx) * 4u,
               (size_t)cw * 4u);
    }
}

static const char* find_backlight(void) {
    DIR* d = opendir("/sys/class/backlight");
    if (!d)
        return NULL;
    struct dirent* ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] == '.')
            continue;
        snprintf(g_bl_path, sizeof(g_bl_path), "/sys/class/backlight/%s/brightness", ent->d_name);
        break;
    }
    closedir(d);
    return g_bl_path[0] ? g_bl_path : NULL;
}

static int read_int_file(const char* path) {
    FILE* f = fopen(path, "r");
    if (!f)
        return -1;
    char buf[32];
    int  val = -1;
    if (fgets(buf, sizeof(buf), f))
        val = (int)strtol(buf, NULL, 10);
    fclose(f);
    return val;
}

static int write_int_file(const char* path, int val) {
    FILE* f = fopen(path, "w");
    if (!f)
        return -1;
    int w  = fprintf(f, "%d\n", val);
    int fl = fflush(f);
    int er = ferror(f);
    int cl = fclose(f);
    return (w > 0 && fl == 0 && er == 0 && cl == 0) ? 0 : -1;
}

static void restore_backlight(void) {
    if (g_bl_path[0] && g_saved_bl > 0) {
        if (write_int_file(g_bl_path, g_saved_bl) == 0)
            ilog("tacit-bootd: backlight restored to %d", g_saved_bl);
        g_saved_bl = -1;
    }
}

static bool is_simple_framebuffer(const char* card_name) {
    char sys_path[PATH_MAX], target[PATH_MAX];
    snprintf(sys_path, sizeof(sys_path), "/sys/class/drm/%s", card_name);
    ssize_t n = readlink(sys_path, target, sizeof(target) - 1);
    if (n < 0)
        return false;
    target[n] = '\0';
    return strstr(target, "simple-framebuffer") != NULL;
}

static uint32_t get_drm_prop(int fd, uint32_t obj_id, uint32_t obj_type, const char* name, uint64_t* out_val) {
    drmModeObjectPropertiesPtr props = drmModeObjectGetProperties(fd, obj_id, obj_type);
    if (!props)
        return 0;
    uint32_t found = 0;
    for (uint32_t i = 0; i < props->count_props; ++i) {
        drmModePropertyPtr p = drmModeGetProperty(fd, props->props[i]);
        if (!p)
            continue;
        if (strcmp(p->name, name) == 0) {
            found = p->prop_id;
            if (out_val)
                *out_val = props->prop_values[i];
            drmModeFreeProperty(p);
            break;
        }
        drmModeFreeProperty(p);
    }
    drmModeFreeObjectProperties(props);
    return found;
}

static int probe_connector(boot_drm_ctx_t* ctx, drmModeResPtr res, drmModeConnectorPtr conn) {
    if (conn->connection != DRM_MODE_CONNECTED || conn->count_modes <= 0)
        return -1;
    ctx->mode = conn->modes[0];
    for (int i = 0; i < conn->count_modes; ++i) {
        if (conn->modes[i].type & DRM_MODE_TYPE_PREFERRED) {
            ctx->mode = conn->modes[i];
            break;
        }
    }
    ctx->conn_id = conn->connector_id;
    for (int i = 0; i < conn->count_encoders; ++i) {
        drmModeEncoderPtr enc = drmModeGetEncoder(ctx->fd, conn->encoders[i]);
        if (!enc)
            continue;
        for (int c = 0; c < res->count_crtcs; ++c) {
            if (enc->possible_crtcs & (1u << c)) {
                ctx->crtc_id = res->crtcs[c];
                drmModeFreeEncoder(enc);
                return 0;
            }
        }
        drmModeFreeEncoder(enc);
    }
    return -1;
}

static int probe_drm(boot_drm_ctx_t* ctx) {
    drmModeResPtr res = drmModeGetResources(ctx->fd);
    if (!res || res->count_connectors <= 0) {
        if (res)
            drmModeFreeResources(res);
        return -1;
    }
    int rc = -1;
    for (int pass = 0; pass < 4 && rc != 0; ++pass) {
        for (int i = 0; i < res->count_connectors; ++i) {
            drmModeConnectorPtr conn = drmModeGetConnectorCurrent(ctx->fd, res->connectors[i]);
            if (!conn)
                continue;
            if (pass < 2 && conn->connector_type != DRM_MODE_CONNECTOR_eDP &&
                conn->connector_type != DRM_MODE_CONNECTOR_DSI) {
                drmModeFreeConnector(conn);
                continue;
            }
            if (pass % 2 == 1) {
                drmModeFreeConnector(conn);
                conn = drmModeGetConnector(ctx->fd, res->connectors[i]);
                if (!conn)
                    continue;
            }
            rc = probe_connector(ctx, res, conn);
            drmModeFreeConnector(conn);
            if (rc == 0)
                break;
        }
    }
    drmModeFreeResources(res);
    if (rc == 0) {
        vlog("connector %u crtc %u mode %ux%u@%u", ctx->conn_id, ctx->crtc_id,
             ctx->mode.hdisplay, ctx->mode.vdisplay, ctx->mode.vrefresh);
    }
    return rc;
}

static int setup_atomic(boot_drm_ctx_t* ctx) {
    ctx->atomic_ok = 0;
    if (ctx->mode_blob_id)
        drmModeDestroyPropertyBlob(ctx->fd, ctx->mode_blob_id);
    if (ctx->ctm_blob_id)
        drmModeDestroyPropertyBlob(ctx->fd, ctx->ctm_blob_id);
    ctx->mode_blob_id = ctx->ctm_blob_id = 0;

    if (drmSetClientCap(ctx->fd, DRM_CLIENT_CAP_UNIVERSAL_PLANES, 1) != 0 ||
        drmSetClientCap(ctx->fd, DRM_CLIENT_CAP_ATOMIC, 1) != 0)
        return -1;

    drmModeResPtr res = drmModeGetResources(ctx->fd);
    if (!res)
        return -1;
    int crtc_idx = -1;
    for (int i = 0; i < res->count_crtcs; ++i) {
        if (res->crtcs[i] == ctx->crtc_id)
            crtc_idx = i;
    }
    drmModeFreeResources(res);
    if (crtc_idx < 0)
        return -1;

    drmModePlaneResPtr planes = drmModeGetPlaneResources(ctx->fd);
    if (!planes)
        return -1;
    for (uint32_t i = 0; i < planes->count_planes && !ctx->plane_id; ++i) {
        drmModePlanePtr pl = drmModeGetPlane(ctx->fd, planes->planes[i]);
        if (!pl)
            continue;
        uint64_t ptype = 0;
        if ((pl->possible_crtcs & (1u << crtc_idx)) &&
            get_drm_prop(ctx->fd, pl->plane_id, DRM_MODE_OBJECT_PLANE, "type", &ptype) && ptype == 1) {
            ctx->plane_id = pl->plane_id;
        }
        drmModeFreePlane(pl);
    }
    drmModeFreePlaneResources(planes);
    if (!ctx->plane_id)
        return -1;

    ctx->prop_conn_crtc    = get_drm_prop(ctx->fd, ctx->conn_id, DRM_MODE_OBJECT_CONNECTOR, "CRTC_ID", NULL);
    ctx->prop_conn_link    = get_drm_prop(ctx->fd, ctx->conn_id, DRM_MODE_OBJECT_CONNECTOR, "link-status", NULL);
    ctx->prop_crtc_active  = get_drm_prop(ctx->fd, ctx->crtc_id, DRM_MODE_OBJECT_CRTC, "ACTIVE", NULL);
    ctx->prop_crtc_mode    = get_drm_prop(ctx->fd, ctx->crtc_id, DRM_MODE_OBJECT_CRTC, "MODE_ID", NULL);
    ctx->prop_crtc_vrr     = get_drm_prop(ctx->fd, ctx->crtc_id, DRM_MODE_OBJECT_CRTC, "VRR_ENABLED", NULL);
    ctx->prop_crtc_ctm     = get_drm_prop(ctx->fd, ctx->crtc_id, DRM_MODE_OBJECT_CRTC, "CTM", NULL);
    ctx->prop_plane_fb     = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "FB_ID", NULL);
    ctx->prop_plane_crtc   = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_ID", NULL);
    ctx->prop_plane_src_x  = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "SRC_X", NULL);
    ctx->prop_plane_src_y  = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "SRC_Y", NULL);
    ctx->prop_plane_src_w  = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "SRC_W", NULL);
    ctx->prop_plane_src_h  = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "SRC_H", NULL);
    ctx->prop_plane_crtc_x = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_X", NULL);
    ctx->prop_plane_crtc_y = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_Y", NULL);
    ctx->prop_plane_crtc_w = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_W", NULL);
    ctx->prop_plane_crtc_h = get_drm_prop(ctx->fd, ctx->plane_id, DRM_MODE_OBJECT_PLANE, "CRTC_H", NULL);

    if (!ctx->prop_conn_crtc || !ctx->prop_crtc_active || !ctx->prop_crtc_mode || !ctx->prop_plane_fb ||
        !ctx->prop_plane_crtc || !ctx->prop_plane_src_x || !ctx->prop_plane_src_y || !ctx->prop_plane_src_w ||
        !ctx->prop_plane_src_h || !ctx->prop_plane_crtc_x || !ctx->prop_plane_crtc_y || !ctx->prop_plane_crtc_w ||
        !ctx->prop_plane_crtc_h)
        return -1;

    if (drmModeCreatePropertyBlob(ctx->fd, &ctx->mode, sizeof(ctx->mode), &ctx->mode_blob_id) != 0)
        return -1;

    if (ctx->prop_crtc_ctm) {
        struct drm_color_ctm ctm = {0};
        ctm.matrix[0] = ctm.matrix[4] = ctm.matrix[8] = (1ULL << 32);
        if (drmModeCreatePropertyBlob(ctx->fd, &ctm, sizeof(ctm), &ctx->ctm_blob_id) != 0)
            ctx->ctm_blob_id = 0;
    }

    ctx->atomic_ok = 1;
    return 0;
}

static int modeset_commit(boot_drm_ctx_t* ctx, uint32_t fb_id) {
    if (ctx->atomic_ok) {
        drmModeAtomicReqPtr req = drmModeAtomicAlloc();
        if (req) {
            drmModeAtomicAddProperty(req, ctx->conn_id, ctx->prop_conn_crtc, ctx->crtc_id);
            if (ctx->prop_conn_link)
                drmModeAtomicAddProperty(req, ctx->conn_id, ctx->prop_conn_link, 0);
            drmModeAtomicAddProperty(req, ctx->crtc_id, ctx->prop_crtc_active, 1);
            drmModeAtomicAddProperty(req, ctx->crtc_id, ctx->prop_crtc_mode, ctx->mode_blob_id);
            if (ctx->prop_crtc_vrr)
                drmModeAtomicAddProperty(req, ctx->crtc_id, ctx->prop_crtc_vrr, 0);
            if (ctx->ctm_blob_id)
                drmModeAtomicAddProperty(req, ctx->crtc_id, ctx->prop_crtc_ctm, ctx->ctm_blob_id);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_crtc, ctx->crtc_id);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_src_x, 0);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_src_y, 0);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_src_w, (uint64_t)ctx->mode.hdisplay << 16);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_src_h, (uint64_t)ctx->mode.vdisplay << 16);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_crtc_x, 0);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_crtc_y, 0);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_crtc_w, ctx->mode.hdisplay);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_crtc_h, ctx->mode.vdisplay);
            drmModeAtomicAddProperty(req, ctx->plane_id, ctx->prop_plane_fb, fb_id);
            int rc = drmModeAtomicCommit(ctx->fd, req, DRM_MODE_ATOMIC_ALLOW_MODESET, NULL);
            drmModeAtomicFree(req);
            if (rc == 0)
                return 0;
            ilog("tacit-bootd: atomic modeset failed (%s), legacy path", strerror(errno));
            ctx->atomic_ok = 0;
        }
    }
    return drmModeSetCrtc(ctx->fd, ctx->crtc_id, fb_id, 0, 0, &ctx->conn_id, 1, &ctx->mode);
}

static int create_dumb_fb(int fd, dumb_fb_t* fb, uint32_t w, uint32_t h) {
    struct drm_mode_create_dumb creq = { .width = w, .height = h, .bpp = 32 };
    if (drmIoctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &creq) < 0)
        return -1;
    fb->handle = creq.handle;
    fb->pitch  = creq.pitch;
    fb->size   = creq.size;
    if (drmModeAddFB(fd, w, h, 24, 32, fb->pitch, fb->handle, &fb->fb_id) != 0)
        return -1;
    struct drm_mode_map_dumb mreq = { .handle = fb->handle };
    if (drmIoctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &mreq) < 0)
        return -1;
    fb->map = mmap(NULL, fb->size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, mreq.offset);
    if (fb->map == MAP_FAILED) {
        fb->map = NULL;
        return -1;
    }
    return 0;
}

static int load_mode_cache(boot_drm_ctx_t* ctx) {
    int fd = open(MODE_CACHE_PATH, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    mode_cache_t mc;
    ssize_t      n  = read(fd, &mc, sizeof(mc));
    close(fd);
    if (n != sizeof(mc) || mc.magic != MODE_CACHE_MAGIC ||
        mc.mode.hdisplay == 0 || mc.mode.hdisplay > 16384 ||
        mc.mode.vdisplay == 0 || mc.mode.vdisplay > 16384)
        return -1;
    ctx->conn_id = mc.conn_id;
    ctx->crtc_id = mc.crtc_id;
    ctx->mode    = mc.mode;
    return 0;
}

static void save_mode_cache(const boot_drm_ctx_t* ctx) {
    mkdir("/var/lib/tacit-boot", 0755);
    char tmp[] = "/var/lib/tacit-boot/mode.bin.XXXXXX";
    int  fd    = mkstemp(tmp);
    if (fd < 0)
        return;
    mode_cache_t mc = {
        .magic   = MODE_CACHE_MAGIC,
        .conn_id = ctx->conn_id,
        .crtc_id = ctx->crtc_id,
        .mode    = ctx->mode,
    };
    if (write(fd, &mc, sizeof(mc)) == sizeof(mc)) {
        fchmod(fd, 0644);
        close(fd);
        if (rename(tmp, MODE_CACHE_PATH) == 0)
            return;
    } else {
        close(fd);
    }
    unlink(tmp);
}

static bool wayland_socket_ready(void) {
    DIR* d = opendir("/run/user");
    if (!d)
        return false;
    bool           found = false;
    struct dirent* uent;
    while ((uent = readdir(d)) != NULL && !found) {
        if (uent->d_name[0] < '0' || uent->d_name[0] > '9')
            continue;
        char udir[PATH_MAX];
        snprintf(udir, sizeof(udir), "/run/user/%s", uent->d_name);
        DIR* ud = opendir(udir);
        if (!ud)
            continue;
        struct dirent* sent;
        while ((sent = readdir(ud)) != NULL) {
            if (strncmp(sent->d_name, "wayland-", 8) == 0) {
                size_t len = strlen(sent->d_name);
                if (len <= 5 || strcmp(sent->d_name + len - 5, ".lock") != 0) {
                    found = true;
                    break;
                }
            }
        }
        closedir(ud);
    }
    closedir(d);
    return found;
}

int main(int argc, char** argv) {
    FILE* pwf = fopen("/etc/passwd", "r");
    if (pwf) {
        time_t         newest = 0;
        struct passwd* pw;
        while ((pw = fgetpwent(pwf)) != NULL) {
            if (pw->pw_uid < 1000 || pw->pw_uid > 59999 || !pw->pw_dir || pw->pw_dir[0] != '/')
                continue;
            char        cand[PATH_MAX];
            struct stat st;
            snprintf(cand, sizeof(cand), "%s/.local/state/tacit-boot/ground.bgra", pw->pw_dir);
            if (stat(cand, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == pw->pw_uid && st.st_mtime > newest) {
                g_owner_uid = pw->pw_uid;
                memcpy(g_ground_buf, cand, sizeof(g_ground_buf));
                snprintf(g_theme_buf, sizeof(g_theme_buf), "%s/.local/state/tacit-boot/theme.conf", pw->pw_dir);
                newest = st.st_mtime;
            }
        }
        fclose(pwf);
        if (newest > 0) {
            g_ground_path = g_ground_buf;
            g_theme_path  = g_theme_buf;
            vlog("person: uid %u", g_owner_uid);
        }
    }

    if (getenv("TACIT_BOOT_GROUND")) {
        g_owner_uid   = (uid_t)-1;
        g_ground_path = getenv("TACIT_BOOT_GROUND");
    }
    if (getenv("TACIT_BOOT_THEME")) {
        g_owner_uid  = (uid_t)-1;
        g_theme_path = getenv("TACIT_BOOT_THEME");
    }
    const char* kmod = getenv("TACIT_BOOT_MODULE");
    if (kmod && !*kmod)
        kmod = NULL;

    bool        shutdown_mode = false;
    bool        check_cache   = false;
    const char* dry_run_ppm   = NULL;

    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "-v") == 0 || strcmp(argv[i], "--verbose") == 0)
            g_verbose = 1;
        else if (strcmp(argv[i], "--check-cache") == 0)
            check_cache = true;
        else if (strcmp(argv[i], "--shutdown") == 0)
            shutdown_mode = true;
        else if (strcmp(argv[i], "--ground") == 0 && i + 1 < argc) {
            g_owner_uid   = (uid_t)-1;
            g_ground_path = argv[++i];
        } else if (strcmp(argv[i], "--theme") == 0 && i + 1 < argc) {
            g_owner_uid  = (uid_t)-1;
            g_theme_path = argv[++i];
        } else if (strncmp(argv[i], "--dry-run", 9) == 0) {
            if (i + 1 < argc && argv[i + 1][0] != '-')
                dry_run_ppm = argv[++i];
            else
                dry_run_ppm = "/tmp/tacit-boot.ppm";
        }
    }

    ground_img_t img = {0};
    void*        ground_map = NULL;
    size_t       ground_sz  = 0;

    if (!shutdown_mode) {
        struct stat tst;
        int         tfd = open_owned_file(g_theme_path, &tst);
        if (tfd >= 0) {
            FILE* tf = fdopen(tfd, "r");
            if (tf) {
                char line[128];
                while (fgets(line, sizeof(line), tf)) {
                    unsigned r, g, b;
                    if (sscanf(line, "background=#%2x%2x%2x", &r, &g, &b) == 3) {
                        g_bg_r = (uint8_t)r;
                        g_bg_g = (uint8_t)g;
                        g_bg_b = (uint8_t)b;
                    } else if (sscanf(line, "accent=#%2x%2x%2x", &r, &g, &b) == 3) {
                        g_ac_r = (uint8_t)r;
                        g_ac_g = (uint8_t)g;
                        g_ac_b = (uint8_t)b;
                    }
                }
                fclose(tf);
                vlog("theme: bg #%02x%02x%02x accent #%02x%02x%02x",
                     g_bg_r, g_bg_g, g_bg_b, g_ac_r, g_ac_g, g_ac_b);
            } else {
                close(tfd);
            }
        }

        struct stat gst;
        int         gfd = open_owned_file(g_ground_path, &gst);
        if (gfd >= 0) {
            if (gst.st_size >= 8) {
                void* m = mmap(NULL, (size_t)gst.st_size, PROT_READ, MAP_PRIVATE, gfd, 0);
                close(gfd);
                if (m != MAP_FAILED) {
                    const uint32_t* hdr = (const uint32_t*)m;
                    if (hdr[0] > 0 && hdr[0] <= 16384 && hdr[1] > 0 && hdr[1] <= 16384 &&
                        (uint64_t)hdr[0] * hdr[1] * 4u + 8u <= (uint64_t)gst.st_size) {
                        img.width  = hdr[0];
                        img.height = hdr[1];
                        img.pixels = (const uint8_t*)m + 8;
                        ground_map = m;
                        ground_sz  = (size_t)gst.st_size;
                        vlog("asset %s: %ux%u", g_ground_path, img.width, img.height);
                    } else {
                        vlog("asset %s: bad header %ux%u for %zu bytes",
                             g_ground_path, hdr[0], hdr[1], (size_t)gst.st_size);
                        munmap(m, (size_t)gst.st_size);
                    }
                }
            } else {
                close(gfd);
            }
        } else {
            vlog("asset %s: %s", g_ground_path ? g_ground_path : "(none)", strerror(errno));
        }

        if (!img.pixels)
            ilog("tacit-bootd: no ground at %s, flat colour", g_ground_path ? g_ground_path : "(none)");
    }

    if (dry_run_ppm) {
        size_t      sz  = 1920u * 1080u * 4u;
        void*       buf = calloc(1, sz);
        if (!buf)
            return 1;
        frame_buf_t fb = { .map = buf, .width = 1920, .height = 1080, .pitch = 1920u * 4u };
        draw_ground(&fb, &img);
        FILE* pf = fopen(dry_run_ppm, "wb");
        if (!pf) {
            free(buf);
            return 1;
        }
        fprintf(pf, "P6\n%u %u\n255\n", 1920u, 1080u);
        for (size_t i = 0; i < 1920u * 1080u; ++i) {
            uint32_t px     = ((uint32_t*)buf)[i];
            uint8_t  rgb[3] = { (uint8_t)(px >> 16), (uint8_t)(px >> 8), (uint8_t)px };
            fwrite(rgb, 1, 3, pf);
        }
        fclose(pf);
        free(buf);
        fprintf(stderr, "wrote %s\n", dry_run_ppm);
        return 0;
    }

    struct sigaction sa_usr1 = { .sa_handler = on_sigusr1 };
    struct sigaction sa_term = { .sa_handler = on_sigterm };
    sigaction(SIGUSR1, &sa_usr1, NULL);
    sigaction(SIGTERM, &sa_term, NULL);
    sigaction(SIGINT, &sa_term, NULL);

    if (kmod && !shutdown_mode && !check_cache) {
        uint64_t bl_t0 = now_ms();
        while (now_ms() - bl_t0 < 1500u) {
            const char* bl = g_bl_path[0] ? g_bl_path : find_backlight();
            if (bl) {
                int v = read_int_file(bl);
                if (v > 0) {
                    if (write_int_file(bl, 0) == 0) {
                        g_saved_bl = v;
                        ilog("tacit-bootd: backlight off (was %d)", v);
                    } else {
                        ilog("tacit-bootd: cannot blank %s (%s), the panel reset will show", bl, strerror(errno));
                    }
                    break;
                }
            }
            sleep_ms(10);
        }
        uint64_t mp_t0 = now_ms();
        pid_t    pid   = fork();
        if (pid == 0) {
            execl("/sbin/modprobe", "modprobe", kmod, (char*)NULL);
            _exit(127);
        } else if (pid > 0) {
            int st = 0;
            while (waitpid(pid, &st, WNOHANG) != pid) {
                if (now_ms() - mp_t0 >= 10000u) {
                    ilog("tacit-bootd: modprobe %s still running after %dms, giving up", kmod, 10000);
                    restore_backlight();
                    return 0;
                }
                sleep_ms(5);
            }
            ilog("tacit-bootd: modprobe %s -> %d", kmod, st);
            if (st != 0) {
                restore_backlight();
                return 0;
            }
        } else {
            ilog("tacit-bootd: fork: %s", strerror(errno));
            restore_backlight();
            return 0;
        }
    }

    boot_drm_ctx_t ctx = {0};
    int       drm_fd = -1;
    uint64_t  t_start = now_ms();
    while (!g_exit_req && now_ms() - t_start < 20000u) {
        DIR* d = opendir("/dev/dri");
        if (d) {
            struct dirent* ent;
            while ((ent = readdir(d)) != NULL) {
                if (strncmp(ent->d_name, "card", 4) != 0 || is_simple_framebuffer(ent->d_name))
                    continue;
                char path[PATH_MAX];
                snprintf(path, sizeof(path), "/dev/dri/%s", ent->d_name);
                int fd = open(path, O_RDWR | O_CLOEXEC);
                if (fd < 0)
                    continue;
                drmVersionPtr ver = drmGetVersion(fd);
                if (ver) {
                    if (strcmp(ver->name, "simpledrm") != 0) {
                        vlog("drm driver: %s (accept)", ver->name);
                        drmFreeVersion(ver);
                        closedir(d);
                        vlog("using %s", path);
                        drm_fd = fd;
                        goto got_card;
                    }
                    vlog("drm driver: %s (skip)", ver->name);
                    drmFreeVersion(ver);
                }
                close(fd);
                if (++g_drm_rejects > 7)
                    break;
            }
            closedir(d);
        }
        sleep_ms(10);
    }

got_card:
    if (check_cache) {
        uint64_t c0  = now_ms();
        int      ok  = (drm_fd >= 0 && (ctx.fd = (uint32_t)drm_fd, load_mode_cache(&ctx) == 0)) ? 1 : 0;
        uint64_t dt  = now_ms() - c0;
        ilog("cache %s in %lums: conn %u crtc %u mode %ux%u@%u",
             ok ? "hit" : "miss", dt, ctx.conn_id, ctx.crtc_id, ctx.mode.hdisplay, ctx.mode.vdisplay, ctx.mode.vrefresh);
        if (drm_fd >= 0)
            close(drm_fd);
        return ok ? 0 : 1;
    }

    if (drm_fd < 0) {
        ilog("tacit-bootd: no real DRM card appeared in %dms", 20000);
        restore_backlight();
        return 0;
    }

    ctx.fd         = (uint32_t)drm_fd;
    int cached     = load_mode_cache(&ctx);
    if (cached != 0 && probe_drm(&ctx) != 0) {
        ilog("tacit-bootd: no connected output");
        restore_backlight();
        return 0;
    }

    for (int tries = 0; drmSetMaster(drm_fd) != 0; ++tries) {
        sleep_ms(10);
        if (tries == (shutdown_mode ? 300 : 20)) {
            ilog("tacit-bootd: drmSetMaster: %s", strerror(errno));
            restore_backlight();
            return 0;
        }
    }

    dumb_fb_t fb = {0};
    if (create_dumb_fb(drm_fd, &fb, ctx.mode.hdisplay, ctx.mode.vdisplay) != 0) {
        ilog("tacit-bootd: fb_create: %s", strerror(errno));
        if (cached == 0)
            unlink(MODE_CACHE_PATH);
        restore_backlight();
        return 0;
    }

    frame_buf_t fbuf = { .map = fb.map, .width = ctx.mode.hdisplay, .height = ctx.mode.vdisplay, .pitch = fb.pitch };
    draw_ground(&fbuf, &img);

    if (setup_atomic(&ctx) != 0)
        ilog("tacit-bootd: atomic path unavailable, legacy SetCrtc");

    if (modeset_commit(&ctx, fb.fb_id) != 0) {
        if (cached != 0) {
            ilog("tacit-bootd: modeset: %s", strerror(errno));
            restore_backlight();
            return 0;
        }
        ilog("tacit-bootd: cached mode rejected (%s), probing", strerror(errno));
        unlink(MODE_CACHE_PATH);
        if (probe_drm(&ctx) != 0) {
            ilog("tacit-bootd: no output: %s", strerror(errno));
            restore_backlight();
            return 0;
        }
        if (fb.map)
            munmap(fb.map, fb.size);
        if (fb.fb_id)
            drmModeRmFB(drm_fd, fb.fb_id);
        memset(&fb, 0, sizeof(fb));
        if (create_dumb_fb(drm_fd, &fb, ctx.mode.hdisplay, ctx.mode.vdisplay) != 0) {
            ilog("tacit-bootd: fb_create after probe: %s", strerror(errno));
            restore_backlight();
            return 0;
        }
        fbuf.map    = fb.map;
        fbuf.width  = ctx.mode.hdisplay;
        fbuf.height = ctx.mode.vdisplay;
        fbuf.pitch  = fb.pitch;
        draw_ground(&fbuf, &img);
        setup_atomic(&ctx);
        if (modeset_commit(&ctx, fb.fb_id) != 0) {
            ilog("tacit-bootd: modeset: %s", strerror(errno));
            restore_backlight();
            return 0;
        }
    }

    if (cached != 0)
        save_mode_cache(&ctx);

    sleep_ms(5);
    restore_backlight();

    uint64_t link_status = 99, active = 99, ctm = 0;
    get_drm_prop(drm_fd, ctx.conn_id, DRM_MODE_OBJECT_CONNECTOR, "link-status", &link_status);
    get_drm_prop(drm_fd, ctx.crtc_id, DRM_MODE_OBJECT_CRTC, "ACTIVE", &active);
    get_drm_prop(drm_fd, ctx.crtc_id, DRM_MODE_OBJECT_CRTC, "CTM", &ctm);
    ilog("tacit-bootd: %s path, plane %u, link-status %lu, ACTIVE %lu, CTM %lu",
         ctx.atomic_ok ? "atomic" : "legacy", ctx.plane_id, link_status, active, ctm);
    ilog("tacit-bootd: splash up %lums after card appeared (%s)",
         now_ms() - t_start, cached == 0 ? "cache" : "probe");

    uint64_t deadline = now_ms() + 30000u;
    bool     dropped  = false;
    while (!g_exit_req && now_ms() < deadline) {
        if (!shutdown_mode && !dropped && (g_drop_master || now_ms() - t_start >= 10000u)) {
            if (!g_drop_master)
                ilog("tacit-bootd: no release signal after %dms, dropping master anyway", 10000);
            drmDropMaster(drm_fd);
            dropped  = true;
            deadline = now_ms() + 30000u;
            ilog("tacit-bootd: master dropped at +%lums, holding frame", now_ms() - t_start);
        }
        if (dropped && wayland_socket_ready()) {
            sleep_ms(200);
            break;
        }
        sleep_ms(50);
    }

    if (shutdown_mode && now_ms() >= deadline) {
        ilog("tacit-bootd: shutdown still running after %dms, releasing the display", 30000);
        drmDropMaster(drm_fd);
    }

    restore_backlight();
    if (ground_map)
        munmap(ground_map, ground_sz);
    ilog("tacit-bootd: exiting at +%lums", now_ms() - t_start);
    return 0;
}
