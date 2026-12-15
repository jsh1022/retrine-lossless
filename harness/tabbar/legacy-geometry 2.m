#import "../harness-fail.h"
#include "TabBarGeometry.h"
#include "TabBarKeyframeReduction.h"
#include "MinimizeStep.h"

int main(void) {
    for (int count=1;count<=4;count++) for (int width=0;width<=8;width+=8)
        HARNESS_CHECK(SGRTabNativeSlotCenter(width,count,count-1)==0);
    HARNESS_CHECK(SGRTabRoundedRadius(77.019478,79.744039,79.744039/2) == 77.019478/2);
    HARNESS_CHECK(SGRTabRoundedRadius(NAN,80,40) == 0);
    for (int w=1; w<=160; w++) for (int h=1; h<=120; h++) {
        double r = SGRTabRoundedRadius(w,h,h/2.);
        HARNESS_CHECK(r >= 0 && 2*r <= w && 2*r <= h);
    }
    for (int host=320; host<=500; host++) for (int n=1; n<=8; n++) for (int apart=0; apart<=70; apart+=70) {
        double width = SGRTabPlatterWidth(host,apart,n);
        if (n == 4 && !apart && (host == 390 || host == 414)) HARNESS_CHECK(fabs(width-360)<1e-7);
        if (n <= 4) {
            double slot = SGRTabNativeSlotWidth(width,n);
            HARNESS_CHECK(fabs(SGRTabNativeSlotCenter(width,n,0)-slot/2-4)<1e-7);
            HARNESS_CHECK(fabs(SGRTabNativeSlotCenter(width,n,n-1)+slot/2-width+4)<1e-7);
        } else HARNESS_CHECK(SGRTabAdaptivePillWidth(width,n) < width/n);
        if (n < 2) continue;
        double x=floor((host-width-apart)/2), shift=SGRTabRollShift(x,62,52);
        double center=52-x-shift;
        for (int a=0; a<360; a++) {
            double t=a*M_PI/180, px=center+27*cos(t), py=31+27*sin(t);
            HARNESS_CHECK(hypot(px-fmax(31,fmin(width-31,px)),py-31)<=31+1e-8);
        }
    }
    enum { N=141,C=4 };
    double samples[N*C],tol[C]={.06,.06,.06,.06};
    bool keep[N];
    for (int i=0;i<N;i++) {
        double t=i/120.;
        samples[i*C]=160*(1-exp(-8*t)*cos(14*t));
        samples[i*C+1]=20+6*exp(-5*t)*sin(11*t);
        samples[i*C+2]=100+16*exp(-4*t)*sin(15*t);
        samples[i*C+3]=54+12*exp(-4*t)*sin(8*t);
    }
    SGRReduceLinearKeyframes(samples,N,C,tol,keep);
    HARNESS_CHECK(keep[0] && keep[N-1]);
    int keys=1, prev=0;
    for (int i=1;i<N;i++) if (keep[i]) {
        for (int j=prev+1;j<i;j++) for (int c=0;c<C;c++) {
            double t=(double)(j-prev)/(i-prev);
            HARNESS_CHECK(fabs(samples[j*C+c] - ((1-t)*samples[prev*C+c]+t*samples[i*C+c]))<=tol[c]+1e-10);
        }
        keys++; prev=i;
    }
    HARNESS_CHECK(keys<N);
    SGRMinimizeTrack track = {0,false};
    HARNESS_CHECK(SGRMinimizeStepEx(&track,120,0,800,false));
    HARNESS_CHECK(SGRMinimizeStepEx(&track,50,0,800,false));
    HARNESS_CHECK(!SGRMinimizeStepEx(&track,0,0,800,false));
    puts("PASS roll geometry, capsule radii, slot edges, keyframe reduction and expand at top");
    return 0;
}
