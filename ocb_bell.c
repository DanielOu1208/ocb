// ocb-bell: the attention sound of ocb on Windows (attention.sound).
// A short two-tone ding, played detached by tend_terminal when a session
// finishes, a permission is asked, or a form needs an answer.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

int main(void) {
    Beep(880, 120);
    Sleep(60);
    Beep(1174, 180);
    return 0;
}
