#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
#include <string.h>
extern char **environ;

static BOOL visible(pid_t pid) {
    @autoreleasepool {
        NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
        for (NSDictionary *w in windows) {
            if ([w[@"kCGWindowOwnerPID"] intValue] != pid || [w[@"kCGWindowLayer"] intValue] != 0) continue;
            NSDictionary *b = w[@"kCGWindowBounds"];
            if (getenv("SHOW_SIZE")) fprintf(stderr,"%.0fx%.0f\n",[b[@"Width"] doubleValue],[b[@"Height"] doubleValue]);
            if ([b[@"Width"] intValue] >= (getenv("APPKIT_SIZE") ? 300 : 450) && [b[@"Height"] intValue] >= 450 && [w[@"kCGWindowAlpha"] doubleValue] > 0) return YES;
        }
    }
    return NO;
}
static double now(void) {return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)/1e6;}
static double process_ns(struct rusage_info_v4 a, struct rusage_info_v4 b, mach_timebase_info_data_t tb) {
    // proc_pid_rusage reports Mach ticks, even on hosts where the timebase is 1:1.
    double ticks = (b.ri_user_time-a.ri_user_time) + (b.ri_system_time-a.ri_system_time);
    return ticks * (double)tb.numer / tb.denom;
}

static int check_clock(mach_timebase_info_data_t tb) {
    struct rusage_info_v4 a, b;
    if (proc_pid_rusage(getpid(),RUSAGE_INFO_V4,(rusage_info_t *)&a)) return 1;
    uint64_t start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID);
    uint64_t elapsed;
    do {
        elapsed = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start;
    } while (elapsed < 100000000);
    if (proc_pid_rusage(getpid(),RUSAGE_INFO_V4,(rusage_info_t *)&b)) return 1;
    double ratio = process_ns(a,b,tb)/elapsed;
    printf("Timebase %u/%u, CPU clock ratio %.5f\n",tb.numer,tb.denom,ratio);
    return !(ratio > 0.98 && ratio < 1.02);
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    mach_timebase_info_data_t tb;
    if (mach_timebase_info(&tb) != KERN_SUCCESS || !tb.denom) return 1;
    if (!strcmp(argv[1],"--check-clock")) return check_clock(tb);
    BOOL idle = getenv("CNC_MEASURE_IDLE") != NULL;
    visible(-1);
    pid_t pid;
    char *args[] = {argv[1],NULL};
    double start = now();
    if (posix_spawn(&pid,argv[1],NULL,NULL,args,environ)) return 2;
    while (!visible(pid)) {
        if (waitpid(pid,NULL,WNOHANG)!=0) {fprintf(stderr,"Exited before showing a window\n");return 3;}
        if (now()-start>6000) {kill(pid,SIGKILL);waitpid(pid,NULL,0);return 4;}
        usleep(2000);
    }
    double shown = now()-start;
    if (getenv("CNC_FIRST_FRAME")) fprintf(stderr,"start %.6f\n",start);
    if (idle) sleep(10);
    else usleep(500000);
    struct rusage_info_v4 initial, info;
    double begin=now();
    int error=proc_pid_rusage(pid,RUSAGE_INFO_V4,(rusage_info_t *)&initial);
    sleep(idle ? 12 : 1);
    error |= proc_pid_rusage(pid,RUSAGE_INFO_V4,(rusage_info_t *)&info);
    double elapsed=now()-begin;
    if (!error && visible(pid)) {
        double cpu_ns=process_ns(initial,info,tb);
        printf("%.3f,%.4f,%.4f,%.7f,%.4f,%.3f\n",shown,info.ri_phys_footprint/1048576.,
               info.ri_resident_size/1048576.,cpu_ns/elapsed/10000.,
               info.ri_lifetime_max_phys_footprint/1048576.,elapsed);
    } else error=1;
    // Only terminate the disposable child created above.
    kill(pid,SIGKILL);
    waitpid(pid,NULL,0);
    return error;
}
