// SPDX-License-Identifier: GPL-3.0-or-later
// Minimal freestanding interface to the GRUB 2.06 command and terminal APIs.
// i386-pc uses regparm(3), x86_64-efi uses the SysV ABI inside GRUB.
typedef int (*command_func)(void *, int, char **);
extern void *grub_register_command_prio(const char *, command_func, const char *, const char *, int);
extern void grub_unregister_command(void *);
extern int grub_getkey(void);
extern int grub_env_set(const char *, const char *);
extern const char *grub_env_get(const char *);
extern int grub_strcmp(const char *, const char *);
extern void grub_cls(void);
extern void grub_refresh(void);
extern int grub_printf(const char *, ...);

static const char name[] __attribute__((section(".modname"), used)) = "fnselect";
static const char license[] __attribute__((section(".module_license"), used)) = "LICENSE=GPLv3+";
static void *command;

enum { UP = 0x800048, DOWN = 0x800050, HOME = 0x800047, END = 0x80004f };

// fnselect CURSOR TITLE FOOTER BACK_ID ID LABEL [ID LABEL ...]
// Keep the cursor independent of the action so Esc preserves the selection.
static int select_row(void *cmd, int argc, char **argv)
{
    (void)cmd;
    if (argc < 6 || argc % 2)
        return 1;
    const char *saved = grub_env_get(argv[0]);
    const int first = 4, last = argc - 2;
    int row = first;
    for (int i = first; saved && i <= last; i += 2)
        if (!grub_strcmp(saved, argv[i]))
            row = i;

    for (;;) {
        grub_cls();
        grub_printf("\n    %s\n\n", argv[1]);
        for (int i = first; i <= last; i += 2)
            grub_printf(" %s %s\n", i == row ? "->" : "  ", argv[i + 1]);
        grub_printf("\n    Up/Down  Move       Enter  Select / Toggle       Esc  Back\n");
        if (*argv[2])
            grub_printf("\n    %s\n", argv[2]);
        grub_refresh();

        int key = grub_getkey();
        switch (key) {
        case UP: row = row == first ? last : row - 2; break;
        case DOWN: row = row == last ? first : row + 2; break;
        case HOME: row = first; break;
        case END: row = last; break;
        case 27: case '\n': case '\r':
            grub_env_set(argv[0], argv[row]);
            return grub_env_set("fn_choice", argv[key == 27 ? 3 : row]);
        }
    }
}

// Debian bookworm GRUB 2.06, including its additional filesystem callback.
// Keep offsets in step with probe.mod for both target architectures.
struct filesystem {
    void *next, *prev;
    const char *name;
    void *operations[5];
    int (*label)(void *, char **);
};
extern void *grub_device_open(const char *);
extern int grub_device_close(void *);
extern int grub_device_iterate(int (*)(const char *, void *), void *);
extern struct filesystem *grub_fs_probe(void *);
extern void grub_free(void *);
extern int grub_errno;
extern char *grub_strchr(const char *, int);
extern void *grub_fs_autoload_hook;
static void *probe_command;

struct lookup { const char *label; int count; };

static int match_label(const char *device, void *data)
{
    struct lookup *lookup = data;
    if (!grub_strchr(device, ','))
        return 0;
    void *dev = grub_device_open(device);
    if (dev) {
        struct filesystem *fs = grub_fs_probe(dev);
        char *label = 0;
        if (fs && fs->label && !fs->label(dev, &label) && label) {
            if (!grub_strcmp(label, lookup->label)) {
                lookup->count++;
                grub_env_set("fn_device", device);
                grub_env_set("fn_fs", fs->name);
            }
            grub_free(label);
        }
        grub_device_close(dev);
    }
    grub_errno = 0;
    return lookup->count > 1;
}

static int find_label(void *cmd, int argc, char **argv)
{
    (void)cmd;
    if (argc != 1)
        return 1;
    struct lookup lookup = {argv[0], 0};
    void *saved = grub_fs_autoload_hook;
    grub_fs_autoload_hook = 0;
    grub_device_iterate(match_label, &lookup);
    grub_fs_autoload_hook = saved;
    grub_errno = 0;
    return grub_env_set("fn_matches", lookup.count == 1 ? "one" :
                        lookup.count ? "duplicate" : "missing");
}

// Ventoy normal mode wraps the ISO initramfs in a newc archive.
// Inspect the actual boot file, not the presence of another Ventoy disk.
extern void *grub_file_open(const char *, int);
extern __PTRDIFF_TYPE__ grub_file_read(void *, void *, __SIZE_TYPE__);
extern int grub_file_close(void *);
static void *ventoy_command;

static int ventoy_initrd(void *cmd, int argc, char **argv)
{
    (void)cmd;
    if (argc != 1)
        return 1;
    void *file = grub_file_open(argv[0], 0x20000); // GRUB_FILE_TYPE_NO_DECOMPRESS
    if (!file)
        return 1;
    static const char marker[] = "ventoy/init_chain";
    char buf[2048];
    int n = grub_file_read(file, buf, sizeof(buf));
    grub_file_close(file);
    for (int i = 0; i + (int)sizeof(marker) <= n; i++)
        if (buf[i] == 'v' && !grub_strcmp(buf + i, marker))
            return 0;
    return 1;
}

void grub_mod_init(void *module)
{
    (void)module;
    ventoy_command = grub_register_command_prio("fnventoy", ventoy_initrd, 0, "Detect the Ventoy initrd wrapper.", 0);
    probe_command = grub_register_command_prio("fnlabel", find_label, 0, "Find an exact filesystem label.", 0);
    command = grub_register_command_prio(name, select_row, 0, "Select an fnOS boot option.", 0);
}

void grub_mod_fini(void)
{
    grub_unregister_command(ventoy_command);
    grub_unregister_command(probe_command);
    grub_unregister_command(command);
}
