// Rest coordinates and baked Bullet transforms use Blender units (2 per cover).
struct Facet { float4 localID,normal,origin; };
struct Pose { float4 location,rotation; };
struct GlassPoint {
    float4 position [[position]];
    float2 uv;
    float3 normal,view;
    float edge,progress,crack,layer;
    float2 slip;
};
float3 spinGlass(float4 q,float3 v){
    return v+2.*cross(q.xyz,cross(q.xyz,v)+q.w*v);
}
// Keep the camera stationary throughout the impact and rewind.
constant float lensZ=2.62;
constant float focalLength=1.066;
// The baked fracture and all effects use coordinates relative to the
// visible panel. Rotate them around the center of the thick case.
float3 glassWorld(float3 p,constant float *u){
    float offset=u[38]>0. ? .5*u[35]-.0045 : .0755;
    p.xz=rotate2(p.xz+float2(0,offset),u[37])-float2(0,offset);
    return p;
}
float glassScale(float yaw){
    float turn=sin(yaw);
    return focalLength/(lensZ-.0045)*(1.+.028*turn*turn);
}
float4 glassClip(float3 p,constant float *u){
    float2 scale=float2(2.,-2.)*min(u[0],u[1])/float2(u[0],u[1]);
    float dist=lensZ-p.z;
    // Keep the original projection for Director and straight-on shots.
    float blend=u[38]>0. ? 1. : smoothstep(0.,.36,abs(u[37]));
    // Apply extra perspective only to travel away from the printed plane.
    // A point on the print must always match the intact case projection.
    float pivot=u[38]>0. ? .5*u[35]-.0045 : .0755;
    float offset=rotate2(p.xz+float2(0,pivot),-u[37]).y-pivot-.0045;
    float w=1.-.095*(p.z-.0045)-(1.-blend)*(1./(lensZ-.0045)-.095)*offset;
    return float4(p.xy*scale*glassScale(u[37]),(1.-.11/max(.01,dist))*w,w);
}
float2 glassScreen(float3 p,constant float *u){
    float4 clip=glassClip(glassWorld(p,u),u);
    return clip.xy/clip.w*float2(.5,-.5)*float2(u[0],u[1])/min(u[0],u[1]);
}
// The Blender fan includes all four corner rays. Within each wedge this
// map is affine, fixing the outer border and matching both sides of a cut.
float2 strikePoint(constant float *u){ return float2(u[26],u[27]); }
float2 moveImpact(float2 p,constant float *u){
    float2 center=float2(-.087,.055);
    float2 d=p-center;
    float2 span=abs(d)/(1.-sign(d)*center);
    float2 scale=float2(caseWidth,1.);
    return scale*p+(strikePoint(u)-scale*center)*(1.-max(span.x,span.y));
}
float chipRand(uint i){
    i ^= i >> 16; i *= 0x7feb352du; i ^= i >> 15;
    i *= 0x846ca68bu; i ^= i >> 16;
    return float(i & 0xffffffu)/16777216.;
}
float3 shardPosition(Facet facet,device const Pose *frames,constant float *u,thread float &motion,thread float4 &rot){
    uint id=uint(facet.localID.w),count=uint(u[21]);
    // Launch on the same contact clock as the sparks. The first impulse
    // separates the glass during penetration, before slow motion begins.
    float elapsed=max(0.,u[23]-u[24]);
    float spread=smoothstep(.06,.85,elapsed);
    float impulse=mix(.018+.009*exp(-facet.origin.w*6.),.085+.065*exp(-facet.origin.w*3.),spread)*(1.-exp(-elapsed*58.));
    float flight=saturate(elapsed/8.28);
    float drift=.57*(1.-pow(1.-flight,3.))+.43*flight;
    motion=mix(impulse,1.,drift);
    float frame=motion*(u[22]-1.);
    uint start=uint(min(floor(frame),u[22]-2.));
    Pose a=frames[count*start+id],b=frames[count*(start+1)+id];
    float f=frame-float(start);
    rot=normalize(mix(a.rotation,dot(a.rotation,b.rotation)<0.?-b.rotation:b.rotation,f));
    float2 center=moveImpact(facet.origin.xy,u);
    float2 rest=moveImpact(facet.origin.xy+facet.localID.xy,u);
    float3 travel=mix(a.location.xyz,b.location.xyz,f)-facet.origin.xyz;
    uint seed=uint(u[28]);
    uint key=seed+id*13;
    float azimuth=chipRand(key),b0=chipRand(key+1),c=chipRand(key+2);
    float2 dir=float2(cos(6.2831853*azimuth),sin(6.2831853*azimuth));
    float3 origin=float3(center,0.);
    float3 path=origin+travel;
    // One randomly selected piece in each group of twelve approaches the lens.
    uint chosen=uint(chipRand(seed+id/12)*12.);
    if(id%12==chosen){
        bool flyby=facet.origin.w<.48 && c<.6;
        float z=lensZ+(flyby ? .14+.53*b0 : -.92+.47*b0);
        float radius=flyby ? .11+.21*c : .21+.24*c;
        float3 end=float3(dir*radius,z);
        float t=motion*(1.+(.12+.38*b0)*(1.-motion));
        float3 aimed=mix(origin,end,t);
        aimed.xy+=float2(-dir.y,dir.x)*(.52*(c-.5)*t*(1.-t));
        path=mix(path,aimed,smoothstep(.01,.21,motion));
    } else {
        path.xy+=dir*(.08+.21*b0)*motion;
        path.z+=(c-.5)*.65*motion;
    }
    // The jacket radius is .05. Only the pieces at the entry point
    // separate that far initially. Let the exit path open with the drift.
    float2 delta=center-strikePoint(u);
    float2 lane=normalize(float2(u[31],u[32])+.0001);
    float along=dot(delta,lane);
    float reach=u[30]>0. ? 0. : .033+.48*spread;
    float2 away=delta-lane*clamp(along,0.,reach);
    float radius=mix(.11,.29,spread);
    float amount=(1.-smoothstep(.0,radius,length(away)))*mix(.041+.008*azimuth,.13+.04*azimuth,spread);
    path.xy+=normalize(away+.00001)*amount*(1.-exp(-elapsed*64.))*(1.-smoothstep(.22,.66,motion));
    // Extrude the baked mesh in local space, keeping the printed face
    // flush with the lid at impact. Chips use this same transformed surface.
    float thickness=u[35];
    float z=facet.localID.z*(thickness/.009);
    path.z+=.0045-.5*thickness;
    float3 local=spinGlass(rot,float3(rest-center,z));
    if(u[38]>0. || u[42]>0.){
        // Tangential launch velocity omega x radius at the fragment center.
        // Preserve the baked impulse, and let detached pieces travel freely.
        float arm=u[42]>0. ? .08-.5*thickness : 0.;
        path+=float3(-center.y*u[40]-arm*u[41],center.x*u[40],center.x*u[41]);
        local.xy=rotate2(local.xy,u[40]);
        local.xz=rotate2(local.xz,u[41]);
    }
    return path+local;
}
float carriedYaw(constant float *u){
    return (u[38]>0. || u[42]>0.) ? 0. : .125*(1.-exp(-max(0.,u[23]-u[24])));
}
vertex GlassPoint glassVertex(uint v [[vertex_id]],constant float *u [[buffer(0)]],
    device const Facet *mesh [[buffer(1)]],device const Pose *frames [[buffer(2)]]){
    Facet facet=mesh[v];
    float crack=smoothstep(0.,.012,u[23]-u[24]);
    float motion; float4 rot;
    float3 pos=shardPosition(facet,frames,u,motion,rot);
    float3 p=pos;
    float yaw=carriedYaw(u);
    p.xz=rotate2(p.xz,yaw);
    p=glassWorld(p,u);
    float camera=lensZ;
    GlassPoint g;
    g.position=glassClip(p,u);
    g.uv=.5+.5*moveImpact(facet.origin.xy+facet.localID.xy,u);
    float3 bevelNormal=normalize(facet.normal.xyz*float3(1.,1.,.009/u[35]));
    g.normal=spinGlass(rot,bevelNormal);
    g.layer=saturate(.5+facet.localID.z/.009);
    g.normal.xy=rotate2(g.normal.xy,u[40]);
    g.normal.xz=rotate2(g.normal.xz,yaw+u[37]+u[41]);
    g.view=float3(0,0,camera)-p;
    g.edge=1.-abs(facet.normal.z);
    // A small optical shift across each newly separated pane.
    float seed=facet.localID.w;
    float2 tilt=float2(grain(float2(seed,17.)),grain(float2(43.,seed)))-.5;
    g.slip=tilt*.006*crack*(1.-smoothstep(.0,.19,motion));
    g.progress=motion;g.crack=crack;
    return g;
}
float3 studio(float3 r,texture2d<float> tex,float demo){
    float3 c=art(tex,.5+r.xy*(.72+.25*r.z),demo,2.)*.53;
    float stripe=abs(r.x+.29*r.y-.62);
    c+=float3(.74,.93,1.)*(1.-smoothstep(.02,.09,stripe))*1.7;
    c+=float3(1.,.69,.36)*(1.-smoothstep(.018,.045,abs(r.y-.23*r.x+.48)));
    c+=float3(.83,.93,1.)*pow(saturate(dot(r,normalize(float3(-.7,.58,.35)))),22.)*2.6;
    return c;
}
// Use the same screen-facing coordinates on the intact tray and its shards.
float3 rearInsert(texture2d<float> scan,float2 pane,float3 env){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    float2 uv=float2(pane.x/caseWidth,pane.y);
    float edge=min(caseWidth-abs(pane.x),1.-abs(pane.y));
    float3 plastic=float3(.79,.90,.98);
    float3 c=scan.sample(s,.5+.511*uv).rgb;
    c*=.97-.25*exp(-abs(edge-.024)*95.);
    if(edge<.021)c=.22*c+plastic*(.13+.11*cos(edge*498.))+.17*env;
    return c+plastic*.4*exp(-abs(edge-.019)*435.);
}
fragment float4 glassSurface(GlassPoint g [[stage_in]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]]){
    float3 v=normalize(g.view),n=normalize(g.normal);
    if(dot(n,v)<0.)n=-n;
    float cosI=saturate(dot(n,v));
    float3 r=reflect(-v,n);
    float3 env=studio(r,tex,u[5]);
    float f=.044+.956*pow(1.-cosI,5.);
    float3 trans=refract(-v,n,1./1.51);
    float2 delta=trans.xy*(.006+.048*g.edge)/max(.24,abs(trans.z));
    float2 printed=2.*(g.uv+g.slip)-1.;
    float3 ink=u[36]>0. ? rearInsert(tex,printed,env) : jewel(tex,printed,u[5]);
    float2 sampleUV=u[36]>0. ? .5+(g.uv-.5)*float2(1.022/caseWidth,1.022) : g.uv;
    float3 through=art(tex,sampleUV+delta,u[5],0.);
    through.r=art(tex,sampleUV+delta*1.1,u[5],0.).r;
    through.b=art(tex,sampleUV+delta*.90,u[5],0.).b;
    float3 enamel=mix(ink,through,.43);
    float3 face=mix(enamel*(.81+.19*cosI),env,saturate(.105+f))+.09*env;
    float glint=pow(saturate(dot(r,normalize(float3(.32,-.43,.87)))),44.);
    // Absorption on the cut faces and narrow reflections from the studio.
    float3 reflection=env/(1.+env);
    float3 rim=mix(through*.47,reflection,.28+.52*f)+glint*.48;
    // A dark inner tray beneath clear molded plastic. The lips reflect
    // the environment only on the exposed side walls.
    float lid=smoothstep(.49,.70,g.layer);
    float groove=exp(-abs(g.layer-.56)*19.);
    float lip=exp(-min(g.layer,1.-g.layer)*13.);
    rim*=mix(.61,1.04,lid)*(1.-.52*groove);
    rim+=reflection*(.11+.36*lip+.08*lid)+float3(.028,.052,.064)*lid;
    float3 color=mix(face,rim,smoothstep(.001,.32,g.edge));
    float seam=smoothstep(.002,.28,g.edge)*g.crack;
    float3 refracted=art(tex,sampleUV+g.slip+delta*.36,u[5],0.);
    float3 cut=mix(ink,refracted,.58)*(.39+.37*cosI)+reflection*(.05+.13*f);
    float3 pane=mix(ink,cut,seam);
    color=mix(pane,color,smoothstep(.0,.22,g.progress));
    if(u[23]<u[24]) discard_fragment();
    color*=bulletShadow(g.uv*2.-1.,u);
    color*=1.-u[6]*.66*smoothstep(.33,.51,abs(g.position.y/u[1]-.5));
    return float4(color,u[4]==4. ? 1.:smoothstep(.04,.42,u[18]));
}
// Depth-aware lens blur. Limit background bleed at sharp shard silhouettes.
float vaporNoise(float2 p){
    float2 cell=floor(p),s=fract(p);
    s=s*s*(3.-2.*s);
    return mix(mix(grain(cell),grain(cell+float2(1,0)),s.x),
               mix(grain(cell+float2(0,1)),grain(cell+1.),s.x),s.y);
}
