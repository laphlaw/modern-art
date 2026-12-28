// Kid A • a freestanding landscape. Coordinates are east, elevation, north.
// Individual folded cones overlap to form ridges. No cover image is sampled.
constant float4 summits[]={
    {-7.3,6.52,13.8,4.5},{-6.2,6.12,13.5,3.4},{-4.1,6.05,16.4,3.8},
    {-1.9,5.1,15.1,2.7},{1.08,5.59,11.9,2.12},{3.6,5.8,16.7,3.1},
    {6.5,6.28,14.2,3.85},{8.7,6.45,15.1,4.4},{-3.95,4.2,10.6,2.4},
    {-2.33,3.05,8.1,1.62},{-.54,2.23,7.4,1.75},{3.26,4.12,9.4,2.12},
    {4.8,3.84,8.2,2.2},{-6.33,4.25,8.4,2.45},{-5.6,3.76,5.6,2.1},
    {5.6,3.35,5.3,2.55},{-3.25,1.75,4.5,1.64},{2.88,1.3,4.75,1.65},
    {-12.,6.7,16.,5.},{12.,7.,14.5,5.},{-10.,5.3,9.1,3.5},{10.4,5.6,9.4,3.7},
    {-14.,7.1,23.,6.},{-9.,6.5,24.,5.},{-5.7,6.4,21.,3.2},{-3.3,5.4,22.,3.6},
    {-.3,4.2,21.,3.3},{2.4,5.2,20.,3.3},{6.,7.,23.,5.},{9.,6.8,20.,4.},
    {15.,7.5,24.,5.},{-18.,8.,18.,6.},{17.,8.,15.,6.},{-13.,4.7,5.,4.},
    {13.,5.5,5.,5.},{0.,2.2,28.,13.}
};
struct IceCamera {float3 eye,forward,right,up;};
IceCamera iceCamera(constant float *u){
    float t=u[12], mode=u[10];
    float a=t/8.4;
    float3 home=float3(.52*sin(t*.22),3.45+.14*sin(.17*t),-.9+.38*sin(.19*t));
    float3 side=float3(-7.5+.64*sin(.16*t),5.05+.35*sin(.24*t),2.55);
    float3 valley=float3(-.38+.48*sin(.23*t),1.95+.21*sin(.18*t),3.9+.61*sin(.24*t));
    float3 above=float3(5.95+.65*sin(.18*t),7.32+.33*sin(.17*t),6.15);
    float3 eye=home;
    float3 aim=float3(.04,3.96,13.);
    if(mode==0.){
        float segment=fmod(a,4.);
        float blend=smoothstep(0.,1.,fract(segment));
        if(segment<1.)eye=mix(home,side,blend);
        else if(segment<2.)eye=mix(side,valley,blend);
        else if(segment<3.)eye=mix(valley,above,blend);
        else eye=mix(above,home,blend);
    } else if(mode==2.)eye=side;
    else if(mode==3.)eye=valley;
    else if(mode==4.)eye=above;
    aim.y-=smoothstep(5.,8.,eye.y)*.73;
    float3 f=normalize(aim-eye);
    float3 right=normalize(cross(float3(0,1,0),f));
    return IceCamera{eye,f,right,cross(f,right)};
}
float3 iceHorizon(float3 ray,float t,float bass){
    float2 p=float2(atan2(ray.x,ray.z),ray.y);
    float2 brush=p*float2(4.,10.)+float2(t*.021,0.);
    float swirl=fireField(brush+fireField(brush*1.7));
    float cloud=fireField(brush*float2(2.,1.6)+float2(-t*.044,swirl*1.8));
    float glow=exp(-abs(p.y-.041+.09*(swirl-.5))*9.);
    float red=.76*glow*(.44+.92*cloud+.19*bass);
    float3 c=float3(.025,.021,.031)+float3(.083,.075,.072)*swirl;
    c+=float3(.77,.086,.024)*red+float3(.21,.14,.115)*smoothstep(.43,.75,cloud)*exp(-abs(p.y-.18)*6.);
    c*=.49+.68*smoothstep(.24,.61,swirl);
    return c;
}
fragment float4 iceSky(float4 pos [[position]],constant float *u [[buffer(0)]]){
    IceCamera cam=iceCamera(u);
    float2 screen=(pos.xy-.5*float2(u[0],u[1]))/u[1];
    float3 ray=normalize(cam.forward*1.02+cam.right*screen.x-cam.up*screen.y);
    float3 c=iceHorizon(ray,u[12],u[3]);
    if(ray.y<0.){
        float2 lake=cam.eye.xz-ray.xz*cam.eye.y/ray.y;
        float smear=fireField(lake*float2(1.3,8.)+u[12]*.03);
        float3 ground=mix(float3(.07,.09,.14),float3(.56,.6,.64),smear);
        c=mix(c,ground,1.-smoothstep(14.,34.,length(lake-cam.eye.xz)));
    }
    // Project turbulent plumes above the two scorched summits.
    for(int i=0;i<2;i++){
        float3 delta=summits[2*i].xyz-cam.eye;

        float3 v=ray*length(delta)-delta;
        float2 q=float2(dot(v,cam.right),dot(v,cam.up))*(i==0 ? 1.:2.);
        if(abs(q.x)<1.7 && q.y>-.21 && q.y<2.){
            float time=u[12];
            q.x+=.23*q.y+.06*sin(time*2.+q.y*6.);
            float f=fireField(q*float2(5.,3.)-float2(0.,time*1.23));
            float spark=vaporNoise(q*23.-float2(0.,time*4.));
            float d=length(float2(q.x*1.3,q.y-.53))-.51+.77*(f-.5)+.32*(spark-.5);
            float plume=(1.-smoothstep(-.14,.12,d))*smoothstep(-.21,.18,q.y);
            c+=float3(.84,.32,.035)*plume*(.46+.6*spark+.37*u[3]);
        }
    }
    return float4(c+.033*(grain(pos.xy)-.5),1.);
}
struct IcePoint {float4 position [[position]];float3 world;float3 uv;float dist;float fog;};
vertex IcePoint iceVertex(uint vid [[vertex_id]],uint id [[instance_id]],constant float *u [[buffer(0)]]){
    IceCamera cam=iceCamera(u);
    uint k=vid%6,cell=vid/6;
    uint j=cell%80+uint(k==1||k==2||k==4);
    float a=float(j%80)*6.2831853/80.;
    float s=float(cell/80+uint(k==2||k==4||k==5))/40.;
    float seed=float(id)*13.17;
    float4 peak=summits[id];
    float crease=.14*sin(5.*a+seed)+.094*cos(9.*a+seed*2.)+.061*sin(18.*a+seed)+.038*cos(29.*a+seed);
    float ridge=sin(3.*a+seed);
    float apron=s*(.81+.19*s);
    apron+=s*(1.-s)*(.38*sin(seed+6.*s+2.*a)+.12*sin(16.*s+seed+a));
    float radius=peak.w*apron*(1.+crease+.18*ridge+.043*sin(7.*a+9.*s+seed));
    float3 w=peak.xyz;
    w.y=peak.y*(1.-s)-s*.68;
    w.y+=.086*min(1.,s*12.)*sin(21.*a+sin(18.*s+seed)+seed);
    w.xz+=float2(cos(a),sin(a))*radius+float2(sin(seed+1.),cos(seed))*.21*peak.w*s;
    w.x+=peak.w*s*(1.-s)*.92*sin(seed+2.2*s);
    w.y+=.36*s*(1.-s)*sin(seed+7.*a+s*11.);
    float3 rel=w-cam.eye;
    float z=dot(rel,cam.forward);
    float2 xy=float2(dot(rel,cam.right)*u[1]/u[0],dot(rel,cam.up))*2.04;
    float fog=(id==0 || id==2) ? 1.:0.;
    return IcePoint{float4(xy,z-.08,z),w,float3((float(j)/80.)*peak.w*3.,s,seed),z,fog};
}
fragment float4 iceSurface(IcePoint p [[stage_in]],constant float *u [[buffer(0)]]){
    float3 n=normalize(cross(dfdx(p.world),dfdy(p.world)));
    if(dot(n,p.world-iceCamera(u).eye)>0.)n=-n;
    float t=u[12],beat=u[3];
    float2 ink=p.uv.xy+float2(p.uv.z,0.);
    float2 brush=ink*float2(13.,6.);
    float strokes=fireField(brush+float2(.38*sin(33.*ink.y),0.));
    float etch=vaporNoise(ink*float2(78.,27.));
    float cut=dot(n,normalize(float3(.42,.64,-.62)))+1.17*(strokes-.5)+.64*(etch-.5)-.24;
    float3 navy=float3(.036,.058,.102);
    float3 blue=float3(.24,.36,.54);
    float3 snow=mix(float3(.71,.80,.91),float3(1.,.984,.905),.55+.44*sin(p.uv.z));
    float3 c=mix(navy,blue,smoothstep(-.44,.07,cut));
    c=mix(c,snow*.78,smoothstep(.028,.115,cut));
    c=mix(c,snow,smoothstep(.24,.32,cut));
    c*=.86+.19*strokes+.085*etch;
    float scar=(1.-smoothstep(.22,.39,strokes))*smoothstep(.12,.46,etch);
    c=mix(c,navy*.55,scar);
    float altitude=p.world.y;
    float charred=p.fog*(1.-smoothstep(.045,.23,p.uv.y+.26*(strokes-.5)));
    c=mix(c,navy*.21,charred);
    c+=float3(.98,.29,.04)*charred*smoothstep(.33,.02+.58,strokes)*(1.-smoothstep(.0,.08,p.uv.y))*(.59+beat);
    float haze=smoothstep(12.,29.,p.dist);
    c=mix(c,float3(.28,.285,.33),haze*.69);
    float band=altitude+.15*fireField(p.world.xz*.78+t*.012);
    float sheet=(1.-smoothstep(.026,.063,abs(band-1.43)))*.61+
        (1.-smoothstep(.08,.16,abs(band-1.19)))*.52;
    sheet+=.33*(1.-smoothstep(.014,.03,abs(band-1.66)));
    sheet*=smoothstep(4.,9.,p.dist);
    c=mix(c,float3(.71,.735,.77),sheet);
    c+=float3(.85,.115,.027)*(.24+.53*beat)*exp(-abs(altitude-.32)*3.);
    c*=.96+.04*beat+.046*u[8];
    return float4(c+.062*(grain(p.position.xy)-.5),1.);
}
