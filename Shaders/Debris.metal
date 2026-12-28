// Sample actual fracture vertices so each chip begins and ends on its parent.
// The first group is a spray from the impact, the rest peel off traveling edges.
struct ChipPoint {
    float4 position [[position]];
    float3 normal,view;
    float2 uv;
    float opacity;
};
vertex ChipPoint chipVertex(uint index [[vertex_id]],constant float *u [[buffer(0)]],
    device const Facet *mesh [[buffer(1)]],device const Pose *frames [[buffer(2)]]){
    uint id=index/12, v=index%12;
    uint s=13*id+41+uint(u[28]);
    float a=chipRand(s),b=chipRand(s+1),c=chipRand(s+2);
    Facet parent=mesh[uint(chipRand(s+3)*u[25])];
    float motion; float4 rot;
    float3 pos=shardPosition(parent,frames,u,motion,rot);
    bool spray=id<380;
    float time=u[20];
    float release=motion;
    float fade=smoothstep(.01,.12,motion);
    float2 uv=.5+.5*moveImpact(parent.origin.xy+parent.localID.xy,u);
    if(u[38]>0. && !spray && (length(uv-.5)>.5 || length(uv-.5)<.0625))fade=0.;
    if(spray){
        pos=float3(strikePoint(u),.008);
        uv=.5+.5*pos.xy;
        if(u[4]==4.){
            float t=max(0.,u[23]-u[24]-.012*a);
            release=(1.-exp(-t*29.))*.095+(1.-exp(-t*.79))*.665+.035*t;
            fade=smoothstep(0.,.016,t)*(1.-smoothstep(5.,9.4,t));
        }
    }
    float angle=6.2831853*b;
    float3 direction=float3(cos(angle),sin(angle),2.*c-1.);
    float distance=(spray ? 1.35:.50)*(.13+.87*a);
    pos+=direction*release*distance;
    pos.y+=release*(.25*release-.14);
    pos.x+=.027*release*sin(1.26*time+angle);
    float3 axis=normalize(float3(2.*a-1.,2.*b-1.,2.*c-1.)+.0001);
    float turn=angle+time*(.4+chipRand(s+4)*1.65)+release*4.;
    float4 q=float4(axis*sin(turn),cos(turn));
    float sz=chipRand(s+5);
    float radius=.0028+.025*pow(sz,4.);
    float width=.14+.62*chipRand(s+6);
    float3 corners[4]={float3(-1.,0.,0.),float3(.67,-width,.04),float3(.94,width*.46,0.),float3(.21,.02,width*.61)};
    const uint indices[12]={0,1,2,0,3,1,0,2,3,1,3,2};
    uint k=(v/3)*3;
    float3 edgeA=corners[indices[k+1]]-corners[indices[k]];
    float3 edgeB=corners[indices[k+2]]-corners[indices[k]];
    float3 n=spinGlass(q,normalize(cross(edgeA,edgeB)));
    pos+=spinGlass(q,corners[indices[v]])*radius*fade;
    float3 p=pos;
    float yaw=carriedYaw(u);
    p.xz=rotate2(p.xz,yaw);
    n.xz=rotate2(n.xz,yaw+u[37]+(u[42]>0. ? u[41]:0.));
    p=glassWorld(p,u);
    float dist=lensZ-p.z;
    ChipPoint o;
    o.position=glassClip(p,u);
    o.normal=n;o.view=float3(0,0,dist)-float3(p.xy,0);
    o.uv=uv;o.opacity=fade*(.5+.46*sz);
    return o;
}
fragment float4 chipSurface(ChipPoint g [[stage_in]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]]){
    if(g.opacity<.01)discard_fragment();
    float3 v=normalize(g.view),n=normalize(g.normal);
    float3 r=reflect(-v,n);
    float3 tint=art(tex,g.uv,u[5],1.);
    float edge=pow(1.-abs(dot(n,v)),3.);
    float3 light=studio(r,tex,u[5]);
    float3 color=.34*tint+.58*light+float3(.36,.47,.57)*(.36+edge);
    return float4(color,g.opacity);
}

// A hot, short-lived spray and longer cooling flecks. Compute both ends
// of every trail from the replay clock so the return traces the same arcs.
struct ImpactPoint {
    float4 position [[position]];
    float2 local;
    float strength,heat;
};
float3 sparkPath(float3 origin,float3 velocity,float drag,float time){
    return origin+velocity*((1.-exp(-drag*time))/drag)+float3(0,.58*time*time,0);
}
float3 sparkProject(float3 p,constant float *u){
    return float3(glassScreen(p,u),1.-.11/(lensZ-glassWorld(p,u).z));
}
vertex ImpactPoint impactVertex(uint index [[vertex_id]],constant float *u [[buffer(0)]]){
    uint id=index/6,k=index%6;
    uint seed=(id+1)*17+uint((u[26]+1.)*3817.+(u[27]+1.)*731.);
    float a=chipRand(seed),b=chipRand(seed+1),c=chipRand(seed+2);
    bool ember=id>=92;
    float delay=ember ? .19*a*a : .043*a;
    float t=u[23]-u[24]-delay;
    float life=ember ? .54+.91*b : .19+.52*b;
    float age=saturate(t/life);
    float3 entry=normalize(float3(u[31],u[32],u[33]));
    float angle=6.2831853*c;
    if(id%3==0) angle=atan2(-entry.y,-entry.x)+(c-.5)*1.74;
    float speed=ember ? .28+1.32*a : .91+2.3*a*a;
    float3 velocity=float3(cos(angle),sin(angle)-.21,.09+.72*chipRand(seed+3))*speed;
    float3 origin=float3(strikePoint(u),.012);
    float drag=2.1+1.5*chipRand(seed+4);
    float exposure=ember ? .016 : .035+.061*chipRand(seed+5);
    float3 head=sparkProject(sparkPath(origin,velocity,drag,max(0.,t)),u);
    float3 tail=sparkProject(sparkPath(origin,velocity,drag,max(0.,t-exposure)),u);
    float2 delta=head.xy-tail.xy;
    float2 along=delta/max(length(delta),.000001);
    float2 across=float2(-along.y,along.x);
    float width=(.00085+.00145*chipRand(seed+6))*(1.-.58*age);
    float x=(k==1||k==2||k==4) ? 1.:0.;
    float y=(k==2||k==4||k==5) ? 1.:-1.;
    float2 p=mix(tail.xy,head.xy,x)+width*(across*y*5.+along*(x-.5)*8.);
    ImpactPoint o;
    o.position=float4(p*float2(2.,-2.)*min(u[0],u[1])/float2(u[0],u[1]),mix(tail.z,head.z,x),1.);
    o.local=float2(x,y);
    o.strength=smoothstep(.0,.032,t)*(1.-smoothstep(.2,1.,age))*(.65+.65*chipRand(seed+7));
    o.heat=(ember ? .61:1.)*(1.-age);
    return o;
}
fragment float4 impactSurface(ImpactPoint g [[stage_in]]){
    float x=g.local.x,y=g.local.y;
    float taper=smoothstep(0.,.72,x)*(1.-smoothstep(.80,1.,x));
    float core=exp(-y*y*32.)*taper;
    float aura=exp(-y*y*3.8)*sin(3.14159*x);
    float3 hot=mix(float3(1.,.16,.012),float3(1.,.92,.61),g.heat*g.heat);
    return float4(hot*core*1.85+float3(1.,.26,.03)*aura*.31,g.strength);
}
