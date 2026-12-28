// Project a textured height field through a moving perspective camera.
// At blend zero the grid is flat and exactly fits the original artwork.
float4 worldHaze(float4 pos,constant float *u,
                                texture2d<float> cover){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    float2 q=(pos.xy-.5*float2(u[0],u[1]))/min(u[0],u[1]);
    float2 uv=.5+q*.57;
    float3 haze=cover.sample(s,uv,level(6.7)).rgb;
    float vignette=1.-smoothstep(.28,1.3,length(q));
    float edge=max(abs(q.x),abs(q.y));
    float shade=smoothstep(.4,.7,edge);
    return float4(.024+haze*(.08+.26*shade)*vignette+.014*(grain(pos.xy)-.5),1.);
}
fragment float4 worldBackground(float4 pos [[position]],constant float *u [[buffer(0)]],
                                texture2d<float> cover [[texture(0)]]){
    return worldHaze(pos,u,cover);
}
struct WorldPoint {float4 position [[position]]; float2 uv; float light;};
vertex WorldPoint worldVertex(uint v [[vertex_id]],constant float *u [[buffer(0)]],
                              texture2d<float> map [[texture(0)]]){
    uint cell=v/6,k=v%6;
    float2 uv=(float2(cell%224,cell/224)+float2(k==1||k==2||k==4,k==2||k==4||k==5))/224.;
    float t=u[12], gain=smoothstep(0.,2.6,t);
    // LaMa expands the canvas twice, retaining 70% of each axis per pass.
    float expand = u[11]>0. ? 1./.49 : 1.;
    uv=.5+(uv-.5)*expand;
    float2 p=(uv*2.-1.)*float2(1,-1);
    float2 h=float2(.012,0.);
    float l=insertDepth(map,uv-h),r=insertDepth(map,uv+h);
    float a=insertDepth(map,uv-h.yx),b=insertDepth(map,uv+h.yx);
    float d=.36*insertDepth(map,uv)+.16*(l+r+a+b);
    float edge=max(abs(p.x),abs(p.y));
    float z=(d-.48)*.79*gain*(1.-smoothstep(.8,expand,edge));
    // A ten-second orbit with a low pass along the near half of the artwork.
    // Translate the target as well as the camera so the ground passes underneath.
    float phase=t*.62831853;
    float dive=.5-.5*cos(phase);
    float fly=gain*dive;
    float yaw=.55*sin(phase)*gain;
    float pitch=-.79*fly;
    float bank=.09*sin(phase+.32)*gain;
    float3 right=float3(cos(yaw),0.,-sin(yaw));
    float3 eye=float3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
    float3 up=cross(eye,right);
    float3 target=float3(-.10*sin(phase),-.26-.31*sin(phase),.11)*fly;
    float distance=mix(2.12,1.68,gain)-.89*fly;
    // Spread only the far outpainted margin to keep the bank inside the scene.
    if(u[11]>0.) {
        float2 margin=max(abs(p)-1.22,0.);
        p+=sign(p)*margin*margin*6.*gain;
    }
    float3 point=float3(p,z*(1.-.55*fly))-target;
    float2 xy=float2(dot(right,point),dot(up,point));
    xy=cos(bank)*xy+sin(bank)*float2(-xy.y,xy.x);
    float w=distance-dot(eye,point);
    xy*=1.9928*min(u[0],u[1])/float2(u[0],u[1]);
    float3 n=normalize(float3(l-r,b-a,.062));
    float3 light=normalize(float3(sin(.63*t),.65,1.4));
    float shade=1.+gain*.19*(dot(light,n)-light.z);
    return WorldPoint{float4(xy,w-.045,w),uv,shade};
}
fragment float4 worldSurface(WorldPoint p [[stage_in]],texture2d<float> cover [[texture(0)]],
                             texture2d<float> extended [[texture(4)]],constant float *u [[buffer(0)]]){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    float3 color=cover.sample(s,p.uv).rgb;
    if(u[11]>0.){
        float2 q=abs(p.uv-.5)*2.;
        float edge=max(q.x,q.y);
        float gain=smoothstep(0.,2.6,u[12]);
        float3 border=extended.sample(s,.5+(p.uv-.5)*.49).rgb;
        color=mix(color,border,smoothstep(.987,1.,edge));
        float fade=1.-smoothstep(1.+.85*gain,1.001+1.03*gain,edge);
        color=mix(worldHaze(p.position,u,cover).rgb,color,fade);
    }
    return float4(color*p.light,1.);
}
