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

void grub_mod_init(void *module)
{
    (void)module;
    command = grub_register_command_prio(name, select_row, 0, "Select an fnOS boot option.", 0);
}

void grub_mod_fini(void)
{
    grub_unregister_command(command);
}
