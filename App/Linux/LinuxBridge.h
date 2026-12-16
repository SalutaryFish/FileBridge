// What Swift sees of the Linux emulator. Kept free of the emulator's own headers.
#pragma once
#include <stddef.h>

/// Starts Linux and its first program. `root` holds data/ and meta.db. `argv` and `envp` are
/// strings one after another, each ending in a NUL, as execve takes them. Returns 0, or a
/// negative Linux error number.
int fb_linux_boot(const char *root, const char *socket_dir, const char *argv, size_t argc, const char *envp);

/// Sends the app's error output, and a note on any crash, to this file. Call before starting.
void fb_linux_log_open(const char *path);

/// Called on any thread when there is output to read, or when Linux stopped.
void fb_linux_set_callbacks(void (*ready)(void), void (*stopped)(int code));

/// Takes up to `max` bytes of terminal output. Returns how many.
size_t fb_linux_read(void *buf, size_t max);

/// Sends keystrokes to the terminal.
void fb_linux_write(const void *buf, size_t len);

/// Tells programs the terminal's size in characters.
void fb_linux_resize(int cols, int rows);
