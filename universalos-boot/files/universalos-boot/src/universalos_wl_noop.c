#include <stdint.h>
#include <wayland-server-core.h>

extern const struct wl_interface wl_surface_interface;

static const struct wl_interface* appmenu_types[] = {
    NULL,
};

static const struct wl_interface* appmenu_mgr_create_types[] = {
    NULL, /* new_id */
    &wl_surface_interface,
};

static const struct wl_message org_kde_kwin_appmenu_requests[] = {
    { "set_address", "ss", appmenu_types },
    { "release", "", appmenu_types },
};

const struct wl_interface org_kde_kwin_appmenu_interface = {
    "org_kde_kwin_appmenu", 1,
    2, org_kde_kwin_appmenu_requests,
    0, NULL,
};

static const struct wl_message org_kde_kwin_appmenu_manager_requests[] = {
    { "create", "no", appmenu_mgr_create_types },
};

const struct wl_interface org_kde_kwin_appmenu_manager_interface = {
    "org_kde_kwin_appmenu_manager", 1,
    1, org_kde_kwin_appmenu_manager_requests,
    0, NULL,
};

static int noop_appmenu_dispatcher(const void* implementation, void* target, uint32_t opcode,
                                   const struct wl_message* message, union wl_argument* args) {
    (void)implementation;
    (void)message;
    (void)args;
    struct wl_resource* res = (struct wl_resource*)target;
    if (res && opcode == 1)
        wl_resource_destroy(res);
    return 0;
}

static int noop_mgr_dispatcher(const void* implementation, void* target, uint32_t opcode,
                               const struct wl_message* message, union wl_argument* args) {
    (void)implementation;
    (void)message;
    struct wl_resource* res = (struct wl_resource*)target;
    if (res && opcode == 0 && args) {
        struct wl_client* client = wl_resource_get_client(res);
        uint32_t          id     = args[0].n;
        struct wl_resource* child =
            wl_resource_create(client, &org_kde_kwin_appmenu_interface, wl_resource_get_version(res), id);
        if (child)
            wl_resource_set_dispatcher(child, noop_appmenu_dispatcher, NULL, NULL, NULL);
    }
    return 0;
}

const struct wl_interface* tacit_wl_get_appmenu_mgr_interface(void) {
    return &org_kde_kwin_appmenu_manager_interface;
}

const struct wl_interface* tacit_wl_get_appmenu_interface(void) {
    return &org_kde_kwin_appmenu_interface;
}

wl_dispatcher_func_t tacit_wl_get_noop_appmenu_dispatcher(void) {
    return noop_appmenu_dispatcher;
}

wl_dispatcher_func_t tacit_wl_get_noop_mgr_dispatcher(void) {
    return noop_mgr_dispatcher;
}
