#import "paint.h"
#ifdef CNC_SIDEBAR_BENCH
#import <stdatomic.h>

// Single-window benchmark. GPU and presentation callbacks run off the main
// thread. Never borrow an Odin pointer across an asynchronous presentation.
static double sidebarInput;
static int sidebarStep;
static float sidebarWidth;
static bool sidebarTarget;
static atomic_int sidebarStatus;

void cnc_sidebar_input(int step) {
    atomic_store(&sidebarStatus,0);
    sidebarStep=step;
    sidebarInput=CACurrentMediaTime();
}
void cnc_sidebar_frame(float width, bool target) {
    sidebarWidth=width;
    sidebarTarget=target;
}
// A software cover has no Metal presentation timestamp. Request another
// sample on the next paced frame without treating it as a visible target.
void cnc_sidebar_snapshot(void) {
    fprintf(stderr,"software,%d\n",sidebarStep);
    if(sidebarTarget) atomic_store(&sidebarStatus,-1);
}
int cnc_sidebar_status(void) {
    return atomic_exchange(&sidebarStatus,0);
}
// Freeze the main thread sample before dispatching to the render queue.
void cnc_trace_frame(CNCReservation *reservation) {
    int step=sidebarStep;
    float width=sidebarWidth;
    bool target=sidebarTarget;
    double input=sidebarInput;
    reservation.trace=^(id<CAMetalDrawable> drawable,id<MTLCommandBuffer> buffer) {
        double submit=CACurrentMediaTime();
        [buffer addCompletedHandler:^(id<MTLCommandBuffer> cb) {
            fprintf(stderr,"gpu,%d,%.9f,%.9f,%.9f\n",step,submit,cb.GPUStartTime,cb.GPUEndTime);
        }];
        [drawable addPresentedHandler:^(id<MTLDrawable> shown) {
            double stamp=shown.presentedTime;
            fprintf(stderr,"sidebar,%d,%.6f,%d,%.9f,%.9f,%.9f\n",
                    step,width,target,input,submit,stamp);
            if(target) atomic_store(&sidebarStatus,stamp>0?1:-1);
        }];
    };
}
#endif
