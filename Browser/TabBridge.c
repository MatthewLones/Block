// The browser owns this process. Bridge one local stream to native messaging.
// No URLs, extension messages, tokens, HTTP or network ports.
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/types.h>
#include <sys/poll.h>
#include <sys/event.h>
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>
#include <stdio.h>
#include <pwd.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>

static int send_all(int fd, const void *buf, size_t n) {
    const char *p = buf;
    while (n) {
        ssize_t sent = write(fd,p,n);
        if (sent < 0 && errno == EINTR) continue;
        if (sent <= 0) return -1;
        p += sent;
        n -= sent;
    }
    return 0;
}

// Wait for local app startup without repeatedly spawning hosts or polling.
// Register the directory watch before connecting, including at login when
// the browser can start first. Closing the extension always ends this wait.
static int connect_local(const char *directory, struct sockaddr_un *addr) {
    int dir = open(directory,O_EVTONLY|O_CLOEXEC);
    if (dir < 0) return -1;
    int queue = kqueue();
    if (queue < 0) { close(dir); return -1; }
    struct kevent changes[2];
    EV_SET(&changes[0],dir,EVFILT_VNODE,EV_ADD|EV_CLEAR,NOTE_WRITE|NOTE_RENAME|NOTE_DELETE,0,NULL);
    EV_SET(&changes[1],STDIN_FILENO,EVFILT_READ,EV_ADD,0,0,NULL);
    int fd = -1;
    if (kevent(queue,changes,2,NULL,0,NULL) < 0) goto done;
    for (;;) {
        fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) break;
        if (connect(fd,(struct sockaddr *)addr,sizeof(*addr)) == 0) break;
        int error = errno;
        close(fd);
        fd = -1;
        if (error != ECONNREFUSED && error != ENOENT) break;
        // A crash can leave a stale socket. Give bind/listen a short grace
        // period if it is currently being replaced, then sleep until a change.
        if (error == ECONNREFUSED) {
            usleep(60000);
            fd = socket(AF_UNIX,SOCK_STREAM,0);
            if (fd < 0) break;
            if (connect(fd,(struct sockaddr *)addr,sizeof(*addr)) == 0) break;
            close(fd);
            fd = -1;
        }
        struct kevent ev;
        int n;
        do { n = kevent(queue,NULL,0,&ev,1,NULL); } while (n < 0 && errno == EINTR);
        if (n <= 0 || ev.filter == EVFILT_READ || (ev.flags & EV_ERROR) ||
            (ev.fflags & (NOTE_DELETE|NOTE_RENAME))) break;
    }
done:
    close(queue);
    close(dir);
    return fd;
}

int main(void) {
    struct sockaddr_un addr = { .sun_family = AF_UNIX, .sun_len = sizeof(addr) };
    char directory[sizeof(addr.sun_path)];
#ifdef BLOCK_TEST
    const char *temp = getenv("BLOCK_TEST_PATH");
    if (!temp) return 1;
    int length = snprintf(directory,sizeof(directory),"%s",temp);
#else
    struct passwd *pw = getpwuid(getuid());
    if (!pw) return 1;
    int length = snprintf(directory,sizeof(directory),"%s/Library/Application Support/BlockCompanion",pw->pw_dir);
#endif
    if (length <= 0 || length >= (int)sizeof(directory)) return 1;
    int len = snprintf(addr.sun_path,sizeof(addr.sun_path),"%s/tabs.sock",directory);
    if (len <= 0 || len >= (int)sizeof(addr.sun_path)) return 1;
    int fd = connect_local(directory,&addr);
    if (fd < 0) return 1;
    uid_t uid; gid_t gid;
    if (getpeereid(fd,&uid,&gid) || uid != getuid()) return 1;
    // Browser process identity only, for local connection status.
    uint32_t pid = (uint32_t)getppid();
    if (send_all(fd,&pid,sizeof(pid))) return 1;
    struct pollfd fds[] = {{STDIN_FILENO,POLLIN,0},{fd,POLLIN,0}};
    char bytes[4096];
    for (;;) {
        int rc = poll(fds,2,-1);
        if (rc < 0 && errno == EINTR) continue;
        if (rc <= 0 || fds[0].revents) break;
        ssize_t n = read(fd,bytes,sizeof(bytes));
        if (n <= 0 || send_all(STDOUT_FILENO,bytes,(size_t)n)) break;
    }
    return 0;
}
