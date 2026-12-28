// Seed each flake once at separation, then move independently of the lid.
struct AshPoint {
    float4 position [[position]];
    float2 uv;
    float seed, heat, opacity, light;
};
vertex AshPoint ashVertex(uint k [[vertex_id]],uint i [[instance_id]],constant float *u [[buffer(0)]]) {
    float duration=u[12];
    float t=duration>0. ? u[2]:fmod(u[2],burnCycle);
    float rate=duration>0. ? finalBurnStage/duration:burnRate;
    float cycle=t/4.4+chipRand(i*37+1);
    float age=fract(cycle)*4.4;
    float born=t-age;
    uint key=i*47+uint(floor(cycle))*61471+uint(u[28]);
    float x=(chipRand(key)*2.-1.)*1.127;
    float reach=abs(x+.48);
    float burnPhase=saturate(born*rate/finalBurnStage);
    float y=lidFront(x,burnPhase)+.09*sin(6.*x+born*.4)
        +.095*(fireField(float2(x*3.7,born*.17))-.45);
    float alive=smoothstep(.0,.13,age)*(1.-smoothstep(2.6,4.4,age))
        *smoothstep(0.,.18,born*rate*.19-reach)*smoothstep(-1.12,-.95,y);
    if(duration>0.) alive*=1.-smoothstep(.97,1.,t/duration);
    float seed=chipRand(key+1), phase=seed*6.283;
    float mass=chipRand(key+2);
    bool loft=mass<.26;
    float landing=.66+1.7*(1.-mass);
    float flight=loft ? age:min(age,landing);
    float flutter=phase+flight*(2.+4.*chipRand(key+3));
    float wind=.08*sin(2.3*x+born*1.7)+.14*(chipRand(key+4)-.5);
    float2 drift=float2(wind*flight+.046*(sin(flutter)-sin(phase)),.028*(cos(flutter)-cos(phase)));
    drift.y+=flight*(.12+.23*chipRand(key+5));
    float f=flight/landing;
    float altitude=loft ? .08+flight*(.42+.52*seed):.08-.16*f+.68*(1.-mass)*f*(1.-f);
    float3 origin=streetView(float3(float2(x,y)+drift,altitude));
    float distance=streetDistance-origin.z;
    float tumble=sin(phase+flight*(3.+6.*chipRand(key+6)));
    float radius=.0032+.014*pow(chipRand(key+7),4.);
    float2 corner=float2((k==1||k==2||k==4)?1.:-1.,(k==2||k==4||k==5)?1.:-1.);
    float2 local=corner*2.;
    float2 shape=rotate2(local*float2(1.,.18+.55*abs(tumble)),phase+flight*(chipRand(key+8)-.5)*8.);
    float2 size=float2(u[0],u[1]);
    float2 screen=float2(u[10],-.052)+(origin.xy+radius*shape)*u[11]/distance;
    AshPoint out;
    out.position=float4(screen*float2(2.,-2.)*min(size.x,size.y)/size,0.,1.);
    out.seed=seed;
    out.uv=local;
    out.light=.55+.45*tumble;
    out.heat=exp(-age*(.52+chipRand(key+9)*2.4))*(.32+1.45*chipRand(key+10));
    out.opacity=alive*(.5+.49*chipRand(key+11));
    return out;
}
fragment float4 ashSurface(AshPoint a [[stage_in]]) {
    float2 q=a.uv;
    float grit=vaporNoise(q*3.4+a.seed*61.);
    float d=max(abs(q.x+.24*q.y),abs(q.y-.23*q.x))+.24*abs(q.x-q.y)+.48*(grit-.5);
    float aa=clamp(fwidth(d)*.6,.05,.6);
    float body=1.-smoothstep(.83-aa,.83+aa,d);
    float ember=saturate(a.heat*(.49+grit+.46*d));
    float3 coal=float3(.38,.35,.32)*(.24+.76*a.light)*(.4+.85*grit);
    float3 color=coal+float3(1.14,.24,.024)*ember+float3(.4,.52,.18)*pow(ember,5.);
    float halo=.35*ember*ember*exp(-2.*dot(q,q));
    return float4(color,a.opacity*max(body,halo));
}
