#include <metal_stdlib>
using namespace metal;
vertex float4 plane(uint i [[vertex_id]]) {
    return float4(i==1 ? 3. : -1., i==2 ? 3. : -1.,0,1);
}
float2 rotate2(float2 v,float a){
    return v*cos(a)+float2(-v.y,v.x)*sin(a);
}
float grain(float2 p){
    return fract(52.982*fract(dot(p,float2(.06711056,.00583715))));
}
float3 dusk(float2 uv){
    float2 p=uv-.5;
    float3 sky=mix(float3(.10,.045,.28),float3(1.,.30,.17),smoothstep(-.55,.14,p.y));
    float r=length(p+float2(0,.085));
    sky+=float3(.45,.21,.02)*exp(-7.*r);
    if(r<.205) sky=mix(float3(1.,.97,.70),float3(1.,.45,.16),smoothstep(-.26,.15,p.y));
    for(int i=0;i<6;i++){
        float x=p.x*9.+float(i)*23.;
        float hill=.04+.069*i+.049*sin(x)+.018*sin(x*2.7)+.006*sin(x*8.)-.26*abs(p.x);
        if(p.y>hill) sky=mix(float3(.78,.18,.31),float3(.045,.023,.14),float(i)*.195);
    }
    return sky+.075*(grain(floor(uv*850.))-.5);
}
float3 art(texture2d<float> tex,float2 uv,float demo,float lod){
    constexpr sampler s(address::mirrored_repeat,filter::linear,mip_filter::linear);
    if(demo>0.) return dusk(1.-abs(fract(uv*.5)*2.-1.));
    return tex.sample(s,uv,level(lod)).rgb;
}
constexpr sampler linearClamp(address::clamp_to_edge,filter::linear);
float radiusBox(float2 p) {return max(abs(p.x),abs(p.y));}
float3 journey(texture2d<float> tex,texture2d<float> nearMap,texture2d<float> farMap,float2 p,float ready,float demo){
    float d=radiusBox(p);
    float3 c=art(tex,.5+p/.49,demo,0.);
    if(ready>0.){
        float3 outer=farMap.sample(linearClamp,.5+p).rgb;
        float3 middle=nearMap.sample(linearClamp,.5+p/.7).rgb;
        c=mix(c,middle,smoothstep(.222,.244,d));
        c=mix(c,outer,smoothstep(.32,.349,d));
    }
    return c;
}
float3 illuminate(texture2d<float> tex,float2 uv,float3 c,float t,float high,float demo){
    float3 glow=art(tex,uv,demo,3.);
    float warm=smoothstep(.38,.85,glow.r)*smoothstep(.03,.34,glow.r-glow.b);
    float light=smoothstep(.65,1.,dot(c,float3(.25,.62,.13)));
    float fire=.55+.26*sin(31.*t+uv.x*42.)+.19*sin(51.*t+uv.y*73.);
    return c+(warm*glow*float3(1.,.63,.29)+light*c*.4)*fire*(.16+high*1.9);
}
// Project the jacket onto the artwork from a soft upper-left key light.
// Each cross section has its own distance to the glass and penumbra.
float bulletShadow(float2 point,constant float *u){
    float dt=u[29]-u[24];
    if(u[30]>0.)return 1.;
    if(u[4]!=4. || dt < -2.95 || dt > .65) return 1.;
    float2 strike=float2(u[26],u[27]);
    float3 velocity=float3(u[31],u[32],u[33])/u[24];
    float3 tip=float3(strike,0.)+velocity*dt;
    float3 axis=normalize(velocity);
    float2 lightSlope=float2(.29,.66);
    float2 relative=point-tip.xy-tip.z*lightSlope;
    if(dot(relative,relative)>.34) return 1.;
    float shade=0.;
    for(int i=0;i<10;i++){
        float station=.012+.022*i;
        float height=tip.z-axis.z*station;
        float radius=.019+.031*smoothstep(.0,.082,station);
        float penumbra=.007+.175*max(0.,height);
        float2 offset=relative+station*(axis.xy+axis.z*lightSlope);
        float dist=length(offset*float2(1.,.87));
        float coverage=1.-smoothstep(radius-penumbra,radius+penumbra,dist);
        shade=max(shade,coverage*smoothstep(-.024,.015,height)*exp(-2.1*max(0.,height)));
    }
    return 1.-.78*shade;
}
// Jewel case in pane coordinates. The paper insert stays square.
constant float caseWidth=1.138;
float3 jewel(texture2d<float> tex,float2 pane,float demo){
    float2 q=pane;
    float2 inset=(q-float2(.099,0.))/.967;
    float3 paper=art(tex,.5+.5*inset,demo,0.);
    float2 wall=float2(caseWidth,1.)-abs(q);
    float border=min(wall.x,wall.y);
    float skylight=.5+.5*cos(q.y*12.+q.x*3.);
    float3 clear=float3(.76,.875,.94);
    float3 color=paper;
    float edge=1.-radiusBox(inset);
    float gloss=q.x+.51*q.y;
    float soft=.08*exp(-pow(abs(gloss+.68)*4.,2.))+.035*smoothstep(.48,.5,gloss);
    color=color*(1.-.26*exp(-max(0.,edge)*95.))+clear*soft;
    if(edge<0.){
        float track=min(wall.y,caseWidth-q.x);
        float line=.17+.14*skylight+.29*cos(track*445.);
        color=clear*max(.065,line)+.11*paper;
        if(q.x<-.868){
            float rib=.5+.5*cos((q.x+caseWidth)*318.);
            float sheen=.52+.48*cos(8.*q.y);
            color=float3(.034,.041,.054)+clear*(.025+.19*pow(rib,3.)*(.48+.52*sheen));
            color+=clear*.17*exp(-abs(q.x+.886)*170.);
        }
    }
    // Molded retaining tabs.
    float2 tabs=abs(float2(abs(q.x-.099)-.73,abs(q.y)-.975))-float2(.085,.029);
    float tab=max(tabs.x,tabs.y);
    if(tab<0.)color=mix(color,clear,.17);
    color+=clear*.37*exp(-abs(tab)*480.);
    if(border<.019)color=clear*(.16+.27*skylight+.19*cos(border*460.));
    color+=clear*(.34*exp(-abs(border-.004)*530.)+.23*exp(-abs(border-.018)*650.));
    return color;
}
fragment float4 scene(float4 pos [[position]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]],
    texture2d<float> mask [[texture(1)]],texture2d<float> plate [[texture(2)]],
    texture2d<float> nearMap [[texture(3)]],texture2d<float> farMap [[texture(4)]]){
    float2 size=float2(u[0],u[1]);
    float t=u[2], b=u[3], mode=u[4], demo=u[5];
    float2 p=(pos.xy-.5*size)/min(size.x,size.y);
    float r=length(p), a=atan2(p.y,p.x);
    float2 q=rotate2(p,.09*t);
    float3 color=art(tex,.5+q*.75,demo,7.)*.42;
    if(mode==7.) return float4(float3(.014,.009,.014)*exp(-4.*r*r),1.);
    if(mode<.5){
        float phase=r-.014*sin(7.*a+t)-.022*b;
        float ring=fract(phase*13.-t*.31);
        float2 v=rotate2(q,a*-2.+floor(phase*13.-t*.31)*.32);
        float3 ink=art(tex,.5+v*(1.25+.13*ring),demo,2.);
        color+=ink*(.18+.42*pow(ring,4.)+.25*b);
        color+=float3(.9,.75,.6)*.26*smoothstep(.96,1.,ring);
    } else if(mode<1.5){
        float k=abs(fract(a*1.90986+.045*t)-.5)*.523599;
        float2 v=rotate2(float2(r,0.),k);
        color=art(tex,.5+rotate2(v*2.1,.15*t)+float2(.11*t,-b*.1),demo,0.)*.89;
    } else if(mode<2.5){
        float2 v=p+.045*sin(13.*p.yx+t)+.03*cos(9.*q+t);
        v.y-=(.02+.135*u[7])*pow(.5+.5*sin(23.*p.x+2.*sin(11.*p.x+t)),2.)*(.6+.4*sin(3.*t+p.y*4.));
        v+=normalize(p+.00001)*(.012+.04*b)*sin(31.*r-3.*t);
        color=art(tex,.5+v*.81,demo,0.);
    } else if(mode==4.){
        color=art(tex,.5+p*.62,demo,6.)*.26*exp(-2.*r);
    } else {
        bool director=mode>5.5;
        // Director weights: intro, verse, buildup, chorus, solo, breakdown, outro.
        float intro=director ? u[13]:0.,verse=director ? u[14]:0.;
        float rise=director ? u[15]:0.,burst=director ? u[16]:0.;
        float lead=director ? u[17]:0.,shards=director ? u[18]:0.,rest=director ? u[19]:0.;
        float zoom=mode==5. ? 1.:0.;
        float melt=lead*(.63+.52*u[7]);
        float2 dir=float2(sin(.62*t),cos(.43*t))*(1.-rest)*(1.-.44*verse);
        float2 xy=p/mix(.84+.032*b+.04*sin(t*.39),.81,rest+rise+burst);
        xy*=1.+intro*.13*dot(xy,dir);
        xy+=rise*.006*float2(sin(61.*t),cos(53.*t))*(1.+b);
        xy.y-=.105*melt*(.5+.5*sin(23.*xy.x+2.*sin(t+14.*xy.x)))*sin(t*2.+xy.y*3.);
        float edge=radiusBox(xy);
        float2 uv=.5+xy*mix(.945,1.,rest);
        float2 bg=uv-.016*dir;
        float3 back=art(tex,bg,demo,0.);
        float3 front;
        if(u[10]>0.){
            float original=dot(mask.sample(linearClamp,bg).rgb,float3(1.));
            front=mix(back,plate.sample(linearClamp,bg).rgb,smoothstep(.01,.55,original));
            for(int i=0;i<3;i++){
                float phaseOffset=float(i)*2.094;
                float2 drift=float2(sin(t*.83+phaseOffset),cos(t*.67+phaseOffset));
                float2 fg=uv+dir*(.013+.009*b)+drift*.009;
                fg+=.003*float2(sin(t*1.5+fg.y*12.),cos(t*2.+fg.x*15.))*(1.+u[8]);
                float alpha=smoothstep(.08,.93,mask.sample(linearClamp,fg)[i]);
                float shadow=mask.sample(linearClamp,fg-float2(.01,.015))[i];
                front=mix(front*(1.-.25*shadow),art(tex,fg,demo,0.),alpha);
            }
        } else {
            float depth=dot(back,float3(.21,.71,.08));
            front=art(tex,bg+.024*dir*depth,demo,0.);
        }
        front=illuminate(tex,uv,front,t,u[8],demo);
        color=art(tex,.5+rotate2(p,.055*sin(t*.31))*.58,demo,6.)*.46;
        if(director){
            float2 offset=lead*(.013+.018*u[8])*float2(cos(t*2.+xy.y*8.),sin(t*3.));
            if(lead>.001){
                front.r=mix(front.r,art(tex,uv+offset,demo,0.).r,lead);
                front.b=mix(front.b,art(tex,uv-offset,demo,0.).b,lead);
            }
            float3 halo=art(tex,.5+rotate2(p,.19*t),demo,5.);
            color+=halo*verse*(.45+.28*b)*exp(-5.*abs(edge-.5));
            color*=1.-.65*shards;
            front=mix(front,art(tex,uv,demo,0.),rest);
        }
        float opacity=(1.-.46*rise-.94*burst)*(1.-smoothstep(.04,.42,shards));
        color=mix(color,front,opacity*(1.-smoothstep(.497,.501,edge)));
        if(zoom>0.){
            // Fold all radii into a repeating 8:1 zoom with matching endpoints.
            float2 v=rotate2(p,.08*sin(6.283185*u[12]))/exp2(3.*fract(u[12]));
            float radius=max(radiusBox(v),.000001);
            v*=exp2(-3.*floor(log2(16.*radius)/3.));
            float3 outer=journey(tex,nearMap,farMap,v,u[11],demo);
            float3 inner=journey(tex,nearMap,farMap,v*.125,u[11],demo);
            float3 tunnel=mix(outer,inner,smoothstep(.397,.50,radiusBox(v)));
            color=mix(color,tunnel,zoom);
        }
    }
    if(mode<1.5){
        float side=(mode<.5 ? .565 : .355)*(1.+.073*b);
        float2 uv=rotate2(p,.022*sin(t*.6))/side;
        float2 edge=abs(uv)-.471;
        float d=length(max(edge,0.))+min(max(edge.x,edge.y),0.)-.029;
        color*=.95-.65*exp(-max(d,0.)*9.);
        color=mix(color,art(tex,.5+uv,demo,0.),1.-smoothstep(-.0015,.0015,d));
        color+=.24*exp(-abs(d)*370.);
    }
    color*=1.-.68*smoothstep(.29,.78,r);
    color*=1.-u[6]*.73*smoothstep(.26,.52,abs(pos.y/size.y-.5));
    return float4(color+.034*(grain(pos.xy)-.5),1.);
}

// One point per source texel in a 160 x 160 downsample of the sleeve.
struct Dust {
    float4 position [[position]];
    float size [[point_size]];
    float4 tint;
};
vertex Dust scatter(uint i [[vertex_id]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]]){
    float2 uv=(float2(i%160,i/160)+.5)/160.;
    float2 p=uv-.5;
    float t=u[2],rise=u[15],burst=u[16],beat=u[3];
    float seed=grain(floor(uv*160.)),j=grain(floor(uv*160.)+17.);
    float3 c=art(tex,uv,u[5],1.);
    float depth=dot(c,float3(.21,.72,.07))-.5;
    float2 drift=float2(cos(6.283*j+t),sin(6.283*j+t));
    float2 q=p*.81;
    q+=rise*drift*(.006+.065*seed*seed+.014*beat);
    float radius=length(p);
    float spin=burst*(4.8*radius+1.3*sin(.63*t)+.34*beat+.26*j);
    float z=sin(6.28*seed+t*1.4)*.35+depth*.42;
    q=rotate2(q,spin)*(1.+burst*(.38+beat*.35+z));
    q+=burst*(.04+.16*seed*seed)*rotate2(drift,2.*radius+t);
    float minSide=min(u[0],u[1]);
    Dust out;
    out.position=float4(q*float2(2.,-2.)*minSide/float2(u[0],u[1]),0.,1.);
    out.size=max(1.,minSide*(.006+.007*seed+.004*z*burst));
    float3 hue=.56+.44*cos(float3(0.,2.,4.)+radius*14.+t*1.3);
    float3 light=c+.65*burst*hue*(.16+length(c));
    out.tint=float4(light,(rise*.58+burst*.94)*(.55+seed*.6)*(1.-.7*u[6]*smoothstep(.26,.52,abs(out.position.y)*.5)));
    return out;
}
fragment float4 spark(Dust in [[stage_in]],float2 coord [[point_coord]]){
    float r=length(coord-.5);
    return float4(in.tint.rgb,in.tint.a*(exp(-r*r*21.)+.34*exp(-r*r*6.))*(1.-smoothstep(.4,.5,r)));
}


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
// A train of expanding air vortices. Work in the plane of the projected
// shot so every ring follows the same diagonal as the randomized strike.
// Anchor the shared projectile lens to the projected strike point on
// either object, independent of the perspective used for the rotating shell.
float4 projectileClip(float3 pos,float3 strike,constant float *u){
    float3 center=glassWorld(strike,u);
    float dist=lensZ-pos.z;
    // Compress depth beyond the strike so receding shots clear the frame.
    float ratio=dist/(lensZ-center.z);
    float w=glassClip(center,u).w*(ratio>1. ? 1.+.25*(1.-exp(-4.*(ratio-1.))) : ratio);
    float2 scale=float2(2.,-2.)*min(u[0],u[1])/float2(u[0],u[1]);
    return float4(pos.xy*scale*glassScale(u[37]),w*(1.-.11/max(.01,dist)),w);
}
float2 projectileScreen(float3 local,float3 strike,constant float *u){
    float4 clip=projectileClip(glassWorld(local,u),strike,u);
    return clip.xy/max(.001,clip.w)*float2(.5,-.5)*float2(u[0],u[1])/min(u[0],u[1]);
}
float3 wake(texture2d<float> src,float3 color,float2 uv,float2 size,float time,float projectile,float impact,float2 strike,uint seed,constant float *u){
    float3 v=float3(u[31],u[32],u[33])/impact;
    float3 origin=float3(strike,.0045);
    float3 base=origin-normalize(v)*.24;
    float3 tail=base+v*(projectile-impact);
    float2 end=projectileScreen(origin,origin,u);
    float2 rear=projectileScreen(tail,origin,u);
    float2 axis=normalize(end-projectileScreen(base,origin,u)+float2(.000001,0));
    float2 normal=float2(-axis.y,axis.x);
    float2 point=(uv-.5)*size/min(size.x,size.y);
    float x=dot(end-point,axis), y=dot(point-end,normal);
    float start=max(0.,dot(end-rear,axis));
    if(x<start || abs(y)>.23)return color;
    float t=max(0.,time-impact);
    float back=x-start;
    float fade=smoothstep(0.,.018,back)*(1.-smoothstep(.39,1.52,t));
    float age=back+.24*t;
    // Keep the turbulence anchored to the shot, even on rewind.
    float phase=chipRand(seed)*6.2831853;
    float curl=sin(19.*x-3.*t+phase)+.52*sin(37.*x+4.*t-phase);
    y+=.022*t*t+(.002+.021*age)*curl;
    float width=.008+.049*age;
    float2 q=float2(13.*x-t*.81,29.*y+t*1.1)+phase*6.;
    float gust=vaporNoise(q*.72)-.5;
    float fog=.55*vaporNoise(q+gust*1.5)+.30*vaporNoise(q*2.3)+.15*vaporNoise(q*5.);
    float d=y/width+gust*1.55;
    float wisp=exp(-d*d*1.9)*(.3+.7*fog)+.41*exp(-d*d*.39)*fog;
    wisp+=.33*exp(-pow(abs(d-.82*curl)*3.,2.));
    float spacing=.084;
    float wave=(x+.045*t)/spacing;
    float2 bend=0.;
    float sheen=0.,vapor=0.;
    for(int k=-2;k<=2;k++){
        float i=floor(wave+.5)+k;
        if(i<1.)continue;
        uint key=seed+uint(i)*23;
        float a=chipRand(key),b=chipRand(key+1),c=chipRand(key+2);
        float center=(i+.62*(a-.5))*spacing-(.035+.02*c)*t;
        if(center<start+.014)continue;
        float radius=(.028+.061*center+.021*t)*(.68+.68*b);
        float2 p=float2(x-center,y)/radius;
        p.y+=.40*(c-.5)+.10*sin(phase+i+t*2.);
        p.x=(p.x+(.62*(a-.5)+.1*sin(i+2.*t))*p.y)/(.38+.30*c);
        float r=length(p);
        if(r>1.9)continue;
        float2 slope=p/max(.001,r);
        float2 flow=slope*(1.3+.65*b)+float2(i*3.2+phase,t*.83);
        float eddy=vaporNoise(flow+.52*gust);
        float edge=r-1.+.33*(eddy-.5)+.18*gust;
        float band=exp(-edge*edge*(16.+29.*a));
        float arc=smoothstep(.23,.68,eddy+.56*(fog-.5));
        float power=smoothstep(.014,.075,center-start)*exp(-center*.82)*(.47+.68*chipRand(key+3));
        bend+=power*band*(normal*slope.y-axis*slope.x)*(.003+.009*arc);
        float spec=pow(abs(dot(slope,rotate2(float2(.56,-.8285),c-.5))),4.);
        sheen+=power*arc*exp(-edge*edge*125.)*(.06+.53*spec);
        vapor+=power*band*(.13+.68*fog)*arc;
    }
    float2 offset=bend*fade*min(size.x,size.y)/size;
    float3 background=src.sample(linearClamp,uv+offset).rgb;
    background.b=src.sample(linearClamp,uv+offset*1.19).b;
    float3 mist=mix(float3(.32,.46,.49),float3(.84,.96,.99),fog);
    float density=wisp*.76*exp(-age*1.3)+vapor*.85;
    return mix(background,mist,saturate(density*fade))+float3(.64,.93,1.)*sheen*fade;
}
// Project the front lid back to case coordinates so the hot edge stays
// attached to the turning plastic. Positive y points down.
// The preview loops. A timed track traverses the melt once, skipping
// restoration. Turbulence and ash physics still use elapsed seconds.
constant float finalBurnStage=29.4;
// Both materials follow one burn front, with a short lag for the foil.
float lidFront(float x,float phase){
    float spread=sin(3.14159265*phase);
    return 1.-2.31*phase + spread*(.21*abs(x+.48)-.22);
}
constant float burnRate=.5;
constant float burnCycle=36./burnRate;
// The insert sits 10 mm above the pavement. World y points toward the viewer.
constant float streetAngle=-.245, streetPitch=.72, streetDistance=3.9;

float3 streetView(float3 p){
    p.xy=rotate2(p.xy,streetAngle);
    p.yz=rotate2(p.yz,streetPitch);
    return p;
}
float2 streetPlane(float2 ray,float height){
    float cs=cos(streetPitch),sn=sin(streetPitch);
    float d=(streetDistance*cs-height)/max(.12,cs+ray.y*sn);
    return rotate2(float2(ray.x*d,(ray.y*d+height*sn)/cs),-streetAngle);
}
float fireField(float2 p){
    return .56*vaporNoise(p)+.27*vaporNoise(p*2.13+7.4)+.12*vaporNoise(p*4.31)+.05*vaporNoise(p*9.3);
}
// Use the wood ash photograph at two scales. Low-frequency
// relief follows the larger fragments; full resolution retains the fine flakes.
constexpr sampler ashSampler(address::mirrored_repeat,filter::linear,mip_filter::linear);
float2 ashUV(float2 p){return .5+rotate2(p,.47)*float2(.74,1.11);}
float ashHeight(texture2d<float> photo,float2 p,float stage){
    float front=lidFront(p.x,saturate(stage/finalBurnStage));
    float lumps=vaporNoise(rotate2(p,.64)*3.2+17.);
    float relief=photo.sample(ashSampler,ashUV(p),level(2.)).g;
    float2 rim=float2(1.07,.92)-abs(p);
    float margin=min(min(rim.x,rim.y),p.y-front);
    float mound=smoothstep(-.10,.34,margin+.30*(lumps-.5)+.13*(relief-.5));
    float center=1.-smoothstep(.13,1.24,length(p*float2(.89,1.)));
    return mound*(.013+.048*center+.036*lumps+.021*relief);
}
float3 ashBed(texture2d<float> photo,float3 groundColor,float2 ground,float2 ray,float stage,float restore,float t){
    if(stage<.15 || restore>=1. || any(abs(ground)>float2(1.68,1.95))) return groundColor;
    float2 base=ground+float2(.035,.018);
    float2 slope=streetPlane(ray,.92)-ground;
    float2 p=base;
    float height=0.;
    // Walk down the camera ray to the first visible surface, then refine it.
    float bottom=0.,top=.12;
    for(int j=1;j<=6;j++){
        float z=.12-float(j)*.02;
        if(ashHeight(photo,base+slope*z,stage)>z){bottom=z;top=z+.02;break;}
        top=z;
    }
    if(top>.001){
        for(int j=0;j<4;j++){
            float mid=(bottom+top)*.5;
            if(ashHeight(photo,base+slope*mid,stage)>mid)bottom=mid;
            else top=mid;
        }
        height=(bottom+top)*.5;
        p+=slope*height;
    }
    float2 sun=float2(-.79,-.61);
    float cast=ashHeight(photo,base+sun*.115,stage);
    groundColor*=1.-.64*smoothstep(.012,.14,cast)*(1.-restore);
    float2 bounds=abs(p)-float2(caseWidth,1.);
    float consumed=p.y-lidFront(p.x,saturate(stage/finalBurnStage));
    float3 flakes=photo.sample(ashSampler,ashUV(p),level(1.7)).rgb;
    float3 dust=photo.sample(ashSampler,.31+rotate2(p,-.64)*float2(1.38,2.07),level(2.6)).rgb;
    flakes=mix(flakes,dust,.18+.46*fireField(p*4.));
    float grainSize=fireField(rotate2(p,.62)*9.);
    float border=max(bounds.x,bounds.y)+.10+.53*(grainSize-.5)+.24*(.58-flakes.g);
    float coverage=smoothstep(.0,.13,consumed+.07*(grainSize-.5))*(1.-restore);
    float core=1.-smoothstep(-.13,.065,border);
    float scatter=smoothstep(.52,.72,flakes.g)*(1.-smoothstep(.03,.22,border));
    float pockets=fireField(rotate2(p,.32)*3.7);
    float deposit=smoothstep(.23,.57,.55*pockets+.28*grainSize+.17*flakes.g);
    float bed=max(core,scatter*.50)*coverage*(.26+.72*deposit);
    if(bed<.001) return groundColor;
    float2 dx=float2(.022,0.);
    float2 grad=float2(ashHeight(photo,p+dx,stage)-ashHeight(photo,p-dx,stage),
                       ashHeight(photo,p+dx.yx,stage)-ashHeight(photo,p-dx.yx,stage));
    float3 n=normalize(float3(-grad,.052));
    float light=saturate(dot(n,float3(sun*.76,.65)));
    float occlusion=saturate((ashHeight(photo,p+sun*.085,stage)-height-.014)*7.);
    float shade=(.55+.46*light)*(1.-.46*occlusion);
    float3 ash=mix(flakes,float3(flakes.g),.42)*shade;
    ash*=.69+.24*smoothstep(.0,.075,height);
    float warmth=exp(-max(consumed,0.)*5.)*light;
    ash+=float3(.43,.11,.02)*warmth*(.8+.2*sin(4.*t+grainSize*8.));
    return mix(groundColor,ash,bed);
}

// A 120 mm disc with a 15 mm spindle hole and 1.2 mm thick polycarbonate.
// Intersect both faces in case space, retaining the visible inner and outer walls.
float discFront(float x,float phase,float t){
    float bend=.14*sin(5.*x+1.4)+.063*sin(16.*x+t*.73)+.042*sin(34.*x-t);
    float gap=.28*smoothstep(.01,.16,phase)*(1.-smoothstep(.83,1.,phase));
    return lidFront(x+.088,phase)+gap+.35*bend;
}
// Trapped gas blisters in the laminate. The base stays fixed in disc
// coordinates, with pinprick highlights and amber rims on the raised caps.
float3 blisterLayer(float3 substrate,float2 p,float density,float warmth,float pixel){
    float2 cell=floor(p);
    float2 rnd=fract(sin(float2(dot(cell,float2(41.7,81.3)),dot(cell,float2(29.3,17.9))))*9271.37);
    float2 v=fract(p)-.5-.46*(rnd-.5);
    float radius=.085+.32*min(rnd.y,1.65-1.04*rnd.y);
    float2 u=rotate2(v,.38*(rnd.x-.5))*float2(1.,.8+.4*rnd.x)/radius;
    float dist=length(u);
    float aa=clamp(pixel/radius,.065,.62);
    float coverage=(1.-smoothstep(1.-aa,1.+aa,dist))*smoothstep(.03,.36,density-.53*rnd.x);
    float3 normal=normalize(float3(u,sqrt(saturate(1.-dist*dist))+.035));
    float sun=pow(saturate(dot(normal,normalize(float3(-.36,-.45,.82)))),16.);
    float band=pow(saturate(dot(normal,normalize(float3(.42,.71,.43)))),6.);
    float3 cap=substrate*(.27+.58*normal.z)+float3(.29,.21,.107)*band;
    cap+=float3(1.,.93,.73)*sun*(.43+.68*rnd.x+warmth);
    cap+=float3(.115,.083,.056)*smoothstep(.62,.9,dist);
    return mix(substrate,cap,coverage);
}
// Sample the same advancing heat front in world space for the raised
// surface, inner and outer walls and the footprint on the pavement.
float plasticSet(float2 p,float phase){
    float behind=p.y-lidFront(p.x+.088,phase)-.20;
    return smoothstep(-.09,.28,behind)*smoothstep(0.,.12,phase);
}
float2 discMaterial(float2 p,float phase){
    float set=plasticSet(p,phase);
    float a=atan2(p.y,p.x);
    float outer=smoothstep(.35,.95,length(p));
    float scallop=.068+.087*sin(3.*a+.8)+.054*sin(7.*a-.52)+.033*cos(13.*a+1.1)+.016*sin(23.*a);
    float2 lip=p*scallop+.031*float2(sin(9.*p.y),cos(7.*p.x));
    float2 hub=float2(.043+.22*p.x+.024*sin(14.*p.y),-.033-.17*p.y+.018*sin(16.*p.x));
    return p+set*mix(hub,lip,outer);
}
float gasDome(float2 p,float2 center,float2 axes){
    float2 u=(p-center)/axes;
    float v=saturate(1.-dot(u,u));
    return v*v;
}
float discLift(float2 p,float phase,float t){
    float set=plasticSet(p,phase);
    float a=atan2(p.y,p.x);
    float curl=smoothstep(.52,.99,length(p))*pow(.5+.5*sin(5.*a+.8*sin(9.*a)),2.);
    float blisters=.135*gasDome(p,float2(.44,.43),float2(.24,.19))
        +.099*gasDome(p,float2(-.44,.59),float2(.18,.24))
        +.16*gasDome(p,float2(-.56,-.22),float2(.25,.20))
        +.13*gasDome(p,float2(.28,-.59),float2(.31,.20))
        +.08*gasDome(p,float2(.69,-.1),float2(.14,.20))
        +.085*gasDome(p,float2(-.11,.37),float2(.14,.12));
    float swell=1.+(1.-set)*(.64+.31*sin(t*3.2+11.*p.x));
    float folds=.023*sin(9.*p.x+4.*p.y)+.018*cos(14.*p.y+sin(12.*p.x));
    return set*(.024+folds+.175*curl+blisters*swell);
}
float3 compactDisc(float3 bg,float2 ray,float phase,float t,float caseEdge,float restore,float bass){
    float2 center=float2(.088,0.);
    float2 base=streetPlane(ray,-.027)-center;
    float2 slopeRay=streetPlane(ray,.973)-center-base;
    float lift=0.;
    // Find the first point where the camera ray meets the buckled sheet.
    if(length(base)<1.65 && phase>.001){
        float lo=-.025,hi=.32;
        for(int i=1;i<=12;i++){
            float z=.32-float(i)*.029;
            if(z<=discLift(base+z*slopeRay,phase,t)){lo=z;break;}
            hi=z;
        }
        for(int i=0;i<5;i++){
            float z=(lo+hi)*.5;
            if(z<=discLift(base+z*slopeRay,phase,t))lo=z;
            else hi=z;
        }
        lift=(hi+lo)*.5;
    }
    float2 world=base+slopeRay*lift;
    float2 q=discMaterial(world,phase);
    float2 bottom=discMaterial(world-.0192*slopeRay,phase);
    float edge=discFront(world.x,phase,t);
    float d=edge-world.y;
    float ignite=smoothstep(.0,.07,phase)*(1.-smoothstep(.91,1.,phase));
    float rough=fireField(float2(q.x*26.,t*.63));
    float heat=ignite*exp(-abs(d)*6.);
    d+=heat*.115*(rough-.5);
    // Deform the silhouette, spindle hole and printed rings together.
    float r=length(q),rb=length(bottom);
    float aa=max(.001,fwidth(r));
    float face=smoothstep(.12-aa,.12+aa,r)*(1.-smoothstep(.96-aa,.96+aa,r));
    float back=smoothstep(.12-aa,.12+aa,rb)*(1.-smoothstep(.96-aa,.96+aa,rb));
    float wall=max(0.,back-face);
    float charred=1.-smoothstep(-.055,.065,d);
    float shadow=length(discMaterial(streetPlane(ray,-.08)-center-float2(.027,.04)-lift*float2(.35,.46),phase));
    bg*=1.-.65*smoothstep(.08,.16,shadow)*(1.-smoothstep(.95,1.06,shadow))*(1.-restore);
    float angle=atan2(q.y,q.x);
    float spin=.08*sin(.31*t)+.16*heat;
    float a=angle+spin+heat*.37*(rough-.5);
    // Radial diffraction fans and reflected strips of sky.
    float fan=sin(a*2.+.16*r+.3);
    float3 rainbow=.5+.5*cos(float3(0.,2.09,4.18)+fan*10.+r*1.5);
    float band=exp(-fan*fan*12.);
    float sheen=pow(abs(cos(a+.91)),14.)+.26*pow(abs(cos(a-.61)),24.);
    float3 silver=float3(.52,.56,.62)*(.85+.28*sin(a*2.+.57)+.14*sin(a*6.));
    silver*=float3(.36,.43,.56);
    silver+=float3(.34,.37,.42)*sheen+band*(rainbow-.15)*.84;
    silver+=.018*sin(785.*r)+.015*cos(205.*r);
    float3 hub=bg*.48+float3(.13,.145,.16)+.3*sheen;
    float data=smoothstep(.335,.342,r)*(1.-smoothstep(.919,.93,r));
    float3 metalColor=mix(hub,silver,data);
    metalColor+=float3(.6,.62,.67)*(.75*exp(-abs(r-.124)*240.)+.42*exp(-abs(r-.259)*160.)+
        .63*exp(-abs(r-.316)*190.)+.45*exp(-abs(r-.938)*210.)+.84*exp(-abs(r-.955)*310.));
    metalColor*=1.-.55*exp(-abs(r-.30)*105.);
    float bounce=exp(-abs(q.y-caseEdge)*4.)*smoothstep(-1.35,-.98,caseEdge);
    metalColor+=float3(1.,.33,.058)*(.36*heat+.49*bounce)*(.56+.36*sheen+.3*rough);
    metalColor*=1.-.89*ignite*(1.-smoothstep(.0,.14,d+.08*(rough-.5)));

    // The laminate beads up into a thick tarry meniscus and thin strands.
    // Each bead samples its own root so the drop stays round on a steep lip.
    float chord=length(discMaterial(float2(world.x,edge),phase));
    float fuel=ignite*(1.-smoothstep(.92,1.015,chord));
    float2 flow=float2(q.x*6.,q.y*3.4+t*1.7);
    flow.x+=2.2*(fireField(flow*.73)-.5);
    float tongues=fireField(flow);
    float patch=fireField(float2(q.x*4.3,t*.62));
    float fire=smoothstep(.45,.735,tongues+.63*(patch-.5)+.055*bass-1.37*max(d,0.));
    // Pin cooled blisters to the disc instead of sliding them with the flame.
    float2 pores=q*float2(18.,21.)+.13*heat*float2(sin(t),cos(t));
    float2 cell=floor(pores);
    float2 local=fract(pores)-.5;
    float seed=grain(cell);
    float radius=.09+.28*seed+.055*heat*sin(2.4*t+seed*22.);
    float bubble=length(local-.17*float2(sin(seed*17.),cos(seed*38.)))/radius;
    float blister=max(0.,1.-bubble*bubble);
    float gel=fireField(q*11.+.19*heat*float2(sin(t),cos(t)));
    float width=.081+.072*gel;
    float lip=width-abs(d-.038+.048*(gel-.5));
    float strand=-1.;
    for(int j=0;j<2;j++){
        float spacing=j==0 ? .31:.217;
        float id=floor(world.x/spacing);
        float rand=grain(float2(id+41.,j+3.));
        float root=spacing*(id+.24+.52*rand);
        float rootY=discFront(root,phase,t);
        float age=fract(t*(.12+.11*rand)+rand*8.42);
        float stretch=(.075+.24*rand)*smoothstep(.04,.94,age)*(j==0 ? 1.:.59);
        float wet=1.-smoothstep(.89,1.,age);
        float dy=world.y-rootY;
        float dx=world.x-root-.014*sin(13.*dy+t*.81+rand*9.);
        float neck=(.014+.019*rand+.026*exp(-max(0.,dy)*18.))*wet;
        float stem=neck-length(float2(dx,dy-clamp(dy,0.,stretch)));
        float bead=(.022+.025*rand)*wet-length(float2(dx,.84*(dy-stretch)));
        float drop=max(stem,bead);
        drop-=smoothstep(.89,.96,length(float2(root,rootY)));
        strand=max(strand,drop);
    }
    float goo=max(lip,strand);
    float mask=smoothstep(-.006,.005,goo)*ignite;
    float dome=sqrt(saturate(lip/width))*.057+sqrt(saturate(strand/.036))*.034;
    float folds=fireField(q*float2(5.,8.)+.78*gel);
    float height=dome*ignite+.026*folds+.012*gel+.006*blister+.00065*vaporNoise(q*73.);
    float2 slope=float2(dfdx(height),dfdy(height))/max(.0001,float2(length(dfdx(q)),length(dfdy(q))));
    float3 n=normalize(float3(-slope,1.));
    float3 reflection=reflect(normalize(float3(.05,.43,-1.)),n);
    float gloss=pow(saturate(dot(reflection,normalize(float3(-.37,-.44,.83)))),26.);
    float streak=exp(-abs(reflection.x+.37*reflection.y-.31)*19.)*smoothstep(-.3,.35,reflection.z);
    float amber=pow(saturate(.34+.63*gel+.31*n.y+.19*patch),3.);
    float3 resin=float3(.018,.012,.017)+float3(.48,.19,.047)*amber*(.37+.84*patch);
    resin+=float3(.78,.88,1.)*(1.4*gloss+.73*streak+.13*pow(1.-n.z,3.));
    resin+=float3(1.,.43,.11)*(.16+.78*fire)*pow(saturate(-reflection.y),5.);
    resin+=float3(.49,.36,.25)*exp(-abs(bubble-.86)*11.)*saturate(-local.y*6.)*smoothstep(.01,.05,lip);
    // The advancing melt leaves an opaque, puckered black lacquer. Preserve
    // the raised hub and rim highlights even when the foil is fully charred.
    float rings=exp(-abs(r-.124)*235.)+.46*exp(-abs(r-.259)*154.)
        +.7*exp(-abs(r-.316)*170.)+.52*exp(-abs(r-.938)*180.)+exp(-abs(r-.955)*240.);
    // Heat buckles the recording layer in patches. Let iridescent film
    // show through between the raised, blistered areas of dark polymer.
    float2 uv=rotate2(q,.48);
    float2 warped=uv+.095*float2(sin(5.*uv.y+2.*uv.x),sin(6.*uv.x-3.*uv.y));
    float pool=fireField(warped*3.1+8.);
    float flowLine=warped.y+.21*sin(4.*warped.x)+.16*(pool-.5);
    float fold=sin(flowLine*12.+2.*pool);
    float damage=.82*pool+.24*gel+.083*fold+.056;
    float crust=smoothstep(.39,.59,damage);
    float ridge=exp(-abs(damage-.48)*33.);
    float fanAngle=angle+.55*fold+.28*(pool-.5);
    float3 film=.5+.5*cos(float3(.1,2.2,4.3)+5.*sin(fanAngle*2.)+r*2.1);
    float3 foil=float3(.235,.228,.213)+.155*film+.105*fold;
    float spec=pow(saturate(cos(2.*fanAngle+.3)),13.);
    foil+=float3(.91,.96,1.)*(.5*spec+.26*ridge);
    float3 lacquer=mix(foil,float3(.037,.016,.011)+float3(.205,.134,.065)*pow(saturate(.24+.56*fold+.46*gel),2.),crust);
    lacquer+=float3(.93,.74,.45)*ridge*(.11+.72*pow(saturate(.47+.53*fold),3.));
    float density=smoothstep(.43,.72,damage)*smoothstep(.28,.58,gel+.16*pool);
    float2 field=uv+.021*float2(sin(18.*uv.y+5.*uv.x),cos(21.*uv.x-4.*uv.y))+.037*float2(gel,folds);
    float pixel=max(length(dfdx(q)),length(dfdy(q)));
    lacquer=blisterLayer(lacquer,rotate2(field,.87)*41.,density,heat,pixel*41.);
    lacquer=blisterLayer(lacquer,field*10.+.37,density*(.86+.32*fold),heat,pixel*10.);
    float hubMask=1.-smoothstep(.295,.337,r);
    float3 smokedHub=float3(.23,.25,.29)+.29*sheen+.07*film;
    lacquer=mix(lacquer,smokedHub,hubMask*.86);
    float rimLight=.5+.5*cos(2.*angle-.8);
    lacquer+=float3(.72,.77,.85)*rings*(.37+.55*rimLight);
    lacquer+=float3(.96,.27,.038)*heat*(.22+.64*gel);
    // Shade the larger buckles independently of the gas bubbles on the foil.
    float2 e=float2(.008,0.);
    float2 gradient=float2(discLift(world+e,phase,t)-discLift(world-e,phase,t),
                           discLift(world+e.yx,phase,t)-discLift(world-e.yx,phase,t))/.016;
    float3 bent=normalize(float3(-gradient,1.));
    float3 reflected=reflect(normalize(float3(.13,-.69,-.76)),bent);
    float keyLight=saturate(dot(bent,normalize(float3(-.55,-.65,.72))));
    float shine=pow(saturate(dot(reflected,normalize(float3(-.4,-.24,.91)))),17.);
    float rimShine=exp(-abs(reflected.y-.28)*14.)*smoothstep(.15,.75,reflected.z);
    lacquer*=.35+.85*keyLight;
    lacquer+=float3(.88,.90,1.)*(.85*shine+.39*rimShine);
    float3 surface=mix(metalColor,lacquer,charred);
    surface=mix(surface,resin,mask);
    float3 rim=mix(float3(.155,.18,.23)+.23*sheen,float3(.023,.017,.026)+.15*rimLight,charred);
    float3 c=mix(bg,rim,wall*(1.-restore));
    c=mix(c,surface,face*(1.-restore));
    // Small flames flare intermittently, leaving the wet surface visible.
    float flare=fire*fuel*smoothstep(-.05,.035,d)*smoothstep(.055,.15,chord);
    c+=fuel*float3(.14,.046,.012)*exp(-abs(d)*9.)*(.24+patch);
    c=mix(c,float3(1.76,.46,.05)+float3(.3,.53,.43)*smoothstep(.48,.84,tongues),flare);
    return c;
}

float3 burnCase(texture2d<float> src,depth2d<float> depth,texture2d<float> road,texture2d<float> photo,float2 uv,float2 size,float time,float bass,float duration,float streetLens,float shift){
    float2 streetOffset=float2(shift,-.052);
    constexpr sampler s(address::clamp_to_edge,filter::linear);
    bool synced=duration>0.;
    float t=synced ? time:fmod(time,burnCycle);
    float fraction=synced ? saturate(t/duration):0.;
    float stage=synced ? fraction*finalBurnStage:t*burnRate;
    float phase=saturate(stage/finalBurnStage);
    float finish=smoothstep(.91,1.,phase);
    float scale=min(size.x,size.y);
    float2 ray=((uv-.5)*size/scale-streetOffset)/streetLens;
    float2 p=streetPlane(ray,.08);
    float2 ground=streetPlane(ray,-.08);
    float x=p.x,y=p.y;
    constexpr sampler pavement(address::repeat,filter::linear,mip_filter::linear);
    float2 asphaltUV=.5+rotate2(ground,.47)*.115;
    float3 stone=road.sample(pavement,asphaltUV).rgb;
    float vignette=1.-.57*smoothstep(.17,.95,length((uv-.5)*size/scale));
    float3 bg=stone*float3(.78,.85,.96)*vignette;
    float fade=smoothstep(0.,1.6,stage)*(1.-smoothstep(32.,35.8,stage));
    float reach=abs(x+.48);
    float heat=smoothstep(-.08,.2,stage*.19-reach);

    float active=heat*fade*(1.-finish);
    float waves=fireField(float2(x*3.7,t*.17));
    float rough=fireField(float2(x*22.,t*.36));
    // Viscous filaments stretch under gravity and pinch off at varied times.
    float strand=x*8.5+.19*sin(x*14.+t*.47);
    float id=floor(strand);
    float age=fract(t*.245+grain(float2(id,3.)));
    float dx=abs(fract(strand)-.5);
    float drop=exp(-dx*dx*(32.+82.*age))*age*age*(1.-smoothstep(.84,1.,age));
    float sag=.095*(waves-.45)+.04*(rough-.5)+.32*drop+.09*sin(6.*x+t*.4);
    float edge=lidFront(x,phase)+active*sag;
    float h=edge-y;
    float side=caseWidth-abs(x);
    float fuel=active*smoothstep(-.035,.045,side)*smoothstep(-1.22,-.94,edge);
    float2 flow=float2(x*6.,y*3.1+t*2.05);
    float turbulence=fireField(flow*.84+float2(0,t*.51))-.5;
    flow.x+=turbulence*2.7+.44*sin(y*8.+t*2.4+x*3.);
    float plume=fireField(flow+float2(.6*turbulence,-turbulence));
    float flicker=.78+.27*sin(t*7.+x*5.)+.2*bass;
    float soft=active*exp(-abs(h)*4.6);
    float2 sampleP=p;
    sampleP.y-=soft*(.11+.3*drop+.09*waves);
    sampleP.x+=soft*(.06*(rough-.5)+.017*sin(31.*y+5.*x+t));
    // Refract the lid through rising hot air. Broad eddies carry faster
    // ribbons upward, fading with distance from the source.
    float lift=edge-y-active*sag;
    float shimmer=active*smoothstep(-.16,.04,side)*smoothstep(-1.22,-.94,edge)
        *smoothstep(-.035,.21,lift)*(1.-smoothstep(.26,1.16,lift));
    if(shimmer>.001){
        float2 air=float2(x*10.,y*5.5+t*3.9);
        air.x+=2.5*turbulence+.56*sin(y*9.+t*4.+x*4.);
        float eddy=fireField(air)-.5;
        float ribbon=vaporNoise(air*float2(2.7,2.1)+float2(eddy*3.,t*2.))-.5;
        float ripple=vaporNoise(air.yx*1.8+eddy)-.5;
        sampleP+=shimmer*(.8+.46*plume+.18*bass)*float2(.11*eddy+.039*ribbon,.058*ripple);
    }
    float3 warped=streetView(float3(sampleP,.08));
    float2 lookup=.5+(streetOffset+warped.xy*streetLens/(streetDistance-warped.z))*scale/size;
    float3 lid=src.sample(s,lookup).rgb;
    float occupied=depth.read(uint2(clamp(lookup*size,float2(0.),size-1.)))<.9999 ? 1.:0.;
    float soot=active*(1.-smoothstep(.02,.24,h+.09*(plume-.5)));
    lid*=1.-.93*soot;
    float restore=synced ? 0.:smoothstep(31.,35.8,stage);
    float cut=(1.-restore)*mix(heat*smoothstep(-.001,.005,-h+.009*(rough-.5)),1.,finish);
    // Contact occlusion and the longer, softer shadow cast by the lid.
    float front=mix(min(1.,edge-active*sag),1.,restore);
    float2 footprint=abs(ground)-float2(caseWidth,1.);
    float gap=max(max(footprint.x,footprint.y),ground.y-front);
    float2 cast=ground-float2(.065,.055);
    float shadow=max(max(abs(cast.x)-caseWidth,abs(cast.y)-1.),cast.y-front);
    float remains=smoothstep(-1.12,-.98,front);
    bg*=1.-remains*(.52*(1.-smoothstep(-.02,.13,shadow))+.39*exp(-max(gap,0.)*37.));
    float residue=fireField(ground*9.);
    float stain=1.-smoothstep(-.08,.17,max(footprint.x,footprint.y)+.24*(residue-.5));
    bg*=1.-stain*smoothstep(.0,.25,ground.y-front)*(.21+.48*residue)*(1.-restore)*heat;
    bg=ashBed(photo,bg,ground,ray,stage,restore,t);
    float spill=length(float2(max(0.,abs(ground.x)-caseWidth),ground.y-edge+active*sag));
    bg+=stone*float3(2.7,.66,.075)*active*flicker*exp(-spill*3.6)*smoothstep(-1.3,-.93,edge);
    bg=compactDisc(bg,ray,phase,t,edge,restore,bass);
    float3 c=mix(bg,lid,occupied*(1.-cut));
    float hot=fuel*(.52+.8*rough);
    c+=hot*float3(1.,.21,.018)*1.65*exp(-abs(h)*65.);
    float rimDistance=abs(h-active*sag);
    c+=fuel*float3(.86,.12,.015)*exp(-rimDistance*7.)*flicker;
    // Advected smoke, incandescent cores and thin translucent flame tips.
    float height=max(0.,h);
    float smoke=fuel*smoothstep(.12,.48,h)*exp(-height*1.65)*smoothstep(.32,.77,plume);
    c=mix(c,float3(.28,.235,.23),smoke*.62);
    float fire=(plume-.32)*1.75+.45*turbulence+.11*flicker-height*(1.32-.38*waves);
    float intensity=fuel*smoothstep(-.075,.014,h)*smoothstep(.0,.46,fire);
    float3 flame=float3(1.6,.22,.018)+float3(.5,.74,.12)*smoothstep(.18,.62,fire)
                 +float3(.4,.36,.61)*smoothstep(.54,.95,fire);
    c=c*(1.-intensity*.77)+flame*intensity;
    return c;
}

fragment float4 lensPass(float4 pos [[position]],constant float *u [[buffer(0)]],
    texture2d<float> src [[texture(0)]],depth2d<float> depth [[texture(1)]],texture2d<float> road [[texture(2)]],texture2d<float> photo [[texture(3)]]){
    float2 size=float2(u[0],u[1]),uv=pos.xy/size;
    if(u[4]==7.) return float4(burnCase(src,depth,road,photo,uv,size,u[2],u[3],u[12],u[11],u[10]),1.);
    float3 sum=src.read(uint2(pos.xy)).rgb;
    float z=depth.read(uint2(pos.xy));
    float impactTime=u[23]-u[24];
    // Zero is the idle pose, including Bullet off and the wait between shots.
    if(u[38]==0. && u[30]==0. && u[23]>0. && impactTime<1.63)
        sum=wake(src,sum,uv,size,u[23],u[29],u[24],strikePoint(u),uint(u[28]),u);
    if(u[4]==4. && u[43]==0. && impactTime>=0. && impactTime<.85){
        float2 p=(pos.xy-.5*size)/min(size.x,size.y)-glassScreen(float3(strikePoint(u),.0045),u);
        float d=length(p);
        float flash=exp(-impactTime*10.);
        float core=exp(-d*72.)*flash;
        float halo=exp(-d*15.)*exp(-impactTime*5.);
        float scatter=vaporNoise(32.*p+impactTime*2.);
        sum+=float3(1.,.84,.57)*core*3.6;
        sum+=float3(1.,.39,.085)*halo*(.85+.55*scatter);
        // Bounce some amber light onto the newly exposed glass.
        float spill=exp(-abs(d-impactTime*.55)*25.)*exp(-impactTime*4.5);
        sum+=sum*float3(1.,.54,.2)*spill*(.18+.72*scatter);
    }
    if(z>=.99)return float4(sum,1.);
    float target=lensZ;
    float blur=smoothstep(.16,.91,abs((1.-z)/.11-1./target))*min(size.x,size.y)*.011;
    if(u[23]>=0. && u[23]<u[24]+.93) blur=0.;
    if(blur>.45){
        float2 ray=float2(1.,0.);
        for(int i=0;i<18;i++){
            ray=rotate2(ray,2.39996);
            sum+=src.sample(linearClamp,uv+ray*sqrt((i+.5)/18.)*blur/size).rgb;
        }
        sum/=19.;
    }
    return float4(sum,1.);
}

// Turn a copper jacket profile around the flight axis. The tip intersects
// the Blender impact origin at the impact time supplied by the animation clock.
struct Projectile {
    float4 position [[position]];
    float3 normal,view;
    float station;
};
// The projectile and its wake share the same contact plane and lens.
float3 projectileOrigin(constant float *u){
    return float3(strikePoint(u),.0045-u[35]*(u[43]>0. ? .5 : u[30]));
}
vertex Projectile bulletVertex(uint index [[vertex_id]], constant float *u [[buffer(0)]]) {
    const float2 profile[17]={
        float2(0,0),float2(.002,.009),float2(.007,.016),float2(.016,.024),
        float2(.030,.033),float2(.047,.040),float2(.069,.046),float2(.092,.049),
        float2(.12,.05),float2(.181,.05),float2(.184,.047),float2(.194,.047),
        float2(.197,.05),float2(.22,.05),float2(.237,.044),float2(.24,.041),float2(.24,0)};
    uint seg=index/6/48, col=(index/6)%48, k=index%6;
    uint row=seg+uint(k==1||k==2||k==4);
    float a=6.2831853*(float(col)+float(k==2||k==4||k==5))/48.;
    float2 point=profile[row];
    float2 tangent=normalize(profile[seg+1]-profile[seg]);
    if(row>0 && row<9)tangent=normalize(profile[row+1]-profile[row-1]);
    float3 velocity=float3(u[31],u[32],u[33])/u[24];
    float3 axis=normalize(velocity),right=normalize(cross(axis,float3(0,1,0)));
    float3 radial=cos(a)*right+sin(a)*cross(axis,right);
    float3 strike=projectileOrigin(u);
    float3 tip=strike+velocity*(u[29]-u[24]);
    float3 pos=glassWorld(tip-axis*point.x+radial*point.y,u);
    float camera=lensZ;
    Projectile o;
    o.position=projectileClip(pos,strike,u);
    o.view=float3(0.,0.,camera)-pos;
    o.normal=radial*tangent.x+axis*tangent.y;
    o.normal.xz=rotate2(o.normal.xz,u[37]);
    o.station=point.x;
    return o;
}
fragment float4 bulletSurface(Projectile g [[stage_in]],constant float *u [[buffer(0)]],
    texture2d<float> tex [[texture(0)]]){
    float3 n=normalize(g.normal),v=normalize(g.view),r=reflect(-v,n);
    float3 copper=float3(.98,.49,.19);
    float3 env=studio(r,tex,u[5]);
    float strip=exp(-pow(abs(r.y+.52*r.x+.39)*6.,2.));
    float3 body=copper*(.15+.5*saturate(-n.y)+.64*strip)+env*float3(.92,.60,.31);
    body+=float3(1.,.86,.65)*pow(saturate(dot(r,normalize(float3(-.1,-.83,.6)))),18.);
    if(g.station>.182 && g.station<.196)body*=.51;
    if(g.station>.239)body*=.6;
    // Keep a warm rim against the dark opening behind the artwork.
    body+=float3(.62,.26,.07)*pow(1.-abs(dot(n,v)),2.);
    if(u[38]>0.)body+=float3(.16,.074,.024);
    return float4(body,1.);
}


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

// Share the bullet's perspective and depth test on both sides of the disc.
// Each group of 84 billboards spans one launch-vector length.
struct RearVapor {
    float4 position [[position]];
    float2 local;
    float age,alpha,seed,ring;
};
vertex RearVapor rearVaporVertex(uint index [[vertex_id]],constant float *u [[buffer(0)]]){
    uint i=index/6,k=index%6;
    uint key=uint(u[28])+i*13;
    float a=chipRand(key),b=chipRand(key+1),c=chipRand(key+2);
    float3 flight=float3(u[31],u[32],u[33]);
    float3 base=projectileOrigin(u);
    // Sample along the flight axis, not the local depth of a tilted disc.
    // Emit only after the back of the jacket passes each sample.
    float travel=length(flight);
    bool rear=u[30]>0.;
    float station=(float(i)+.62*a)/84.;
    // A rear pass is visible before contact too. Include the jacket and
    // a short wake at launch, then let the disc depth mask hide the middle.
    bool rearPass=rear && u[43]>0.;
    float start=rearPass ? -1.25 : (rear ? .02 : -1.);
    float z=(start+station*(rear && !rearPass ? .98 : 1.))*travel;
    float passed=(z+.24)*u[24]/travel;
    float now=u[29]-u[24];
    float age=(now-passed)/12.5;
    if(u[43]==0.){
        float rate=rear ? 4.3 : 2.1;
        age+=(max(0.,now)-max(0.,passed))*(1./rate-1./12.5);
    }
    float t=max(0.,age);
    float3 center=glassWorld(base+flight*(z/travel),u);
    float phase=chipRand(uint(u[28]))*6.283185;
    float2 curl=float2(sin(z*9.+phase+t*4.),cos(z*7.+phase-t*3.));
    center.xy+=(.012+.055*t)*curl+.031*(float2(a,c)-.5);
    center.y-=.083*t*t;
    bool ring=i%7==2;
    float radius=(ring ? .123+.052*c : .067+.041*b)+t*.117;
    float2 corner=float2(k==1||k==2||k==4 ? 1.:-1.,k==2||k==4||k==5 ? 1.:-1.);
    float2 offset=rotate2(corner*float2(1.,.74+.32*a),b*6.28+t*(c-.5)*2.5);
    float dist=lensZ-center.z;
    RearVapor o;
    o.position=projectileClip(center+float3(offset*radius,0.),base,u);
    o.local=corner;o.seed=a*59.;o.age=t;o.ring=ring?1.:0.;
    o.alpha=smoothstep(0.,u[43]>0. ? .010 : .025,age)*(1.-smoothstep(.18,1.02,t))*smoothstep(.22,.68,dist);
    if(!rear || (rearPass && z<0.)) o.alpha*=1.45;
    if(o.alpha<.001) o.position=float4(2.,2.,2.,1.);
    return o;
}
fragment float4 rearVaporSurface(RearVapor g [[stage_in]]){
    if(g.alpha<.001)discard_fragment();
    float2 p=g.local;
    float2 flow=p*2.6+g.seed+float2(-.65,1.21)*g.age;
    float roll=vaporNoise(flow*.7)-.5;
    float2 q=flow+roll*1.25;
    float fog=.56*vaporNoise(q)+.29*vaporNoise(2.2*q)+.15*vaporNoise(5.*q);
    float r=length(p)+.26*roll;
    float edge=r-.62-.15*(fog-.5);
    float arc=exp(-edge*edge*96.)*smoothstep(.22,.69,fog)*.74;
    float cloud=(1.-smoothstep(.04,.91,r))*smoothstep(.16,.79,fog)*.34;
    float3 mist=mix(float3(.27,.42,.47),float3(.86,.97,1.),fog);
    return float4(mist,g.alpha*mix(cloud,arc,g.ring)*(1.-smoothstep(.83,1.,length(p))));
}

// A 142 x 125 x 10 mm jewel case. Rotate the box about its own center;
// at contact the front surface coincides with the baked fracture mesh.
struct CasePoint {
    float4 position [[position]];
    float3 local,normal,view;
    float face;
};
float3 turnCase(float3 v,float yaw,float pitch){
    v.xz=rotate2(v.xz,yaw);
    v.yz=rotate2(v.yz,pitch);
    return v;
}
vertex CasePoint caseVertex(uint i [[vertex_id]],constant float *u [[buffer(0)]]){
    uint face=i/6,k=i%6;
    float a=(k==1||k==2||k==4)?1.:-1.;
    float b=(k==2||k==4||k==5)?1.:-1.;
    float side=face%2==0 ? 1.:-1.;
    float3 box=face<2 ? float3(a,b,side) : face<4 ? float3(side,b,a):float3(a,side,b);
    float3 normal=face<2 ? float3(0,0,side):face<4 ? float3(side,0,0):float3(0,side,0);
    float3 local=box*float3(caseWidth,1.,.080);
    float phase=u[34]*3.14159265;
    // Keep the case upright on a fixed vertical axis.
    float yaw=-.035*(1.-u[23]/u[24])-.30*sin(phase);
    float pitch=0.;
    if(u[4]==4.) yaw=-u[10];
    if(u[4]==7.) {
        float3 world=streetView(local);
        float d=streetDistance-world.z;
        float2 clip=(u[11]*world.xy+float2(u[10],-.052)*d)*float2(2.,-2.)*min(u[0],u[1])/float2(u[0],u[1]);
        return CasePoint{float4(clip,d-.11,d),local,streetView(normal),float3(0,0,streetDistance)-world,float(face)};
    }
    float3 p=turnCase(local,yaw,pitch);
    // Long-lens perspective on the intact case. At impact yaw is zero
    // and the front plane matches the fracture mesh exactly.
    p.z-=.0755;
    float dist=lensZ-p.z;
    float w=1.-.095*(p.z-.0045);
    float scale=glassScale(yaw);
    float2 clip=p.xy*float2(2.,-2.)*min(u[0],u[1])/float2(u[0],u[1])*scale;
    CasePoint out;
    out.position=float4(clip,(1.-.11/dist)*w,w);
    out.normal=turnCase(normal,yaw,pitch);
    out.local=local;out.view=float3(0,0,lensZ)-p;out.face=float(face);
    return out;
}
fragment float4 caseSurface(CasePoint g [[stage_in]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]],texture2d<float> rear [[texture(1)]]){
    float3 n=normalize(g.normal),v=normalize(g.view);
    float3 r=reflect(-v,n);
    float3 plastic=float3(.79,.90,.98);
    float3 env=studio(r,tex,u[5]);
    float3 c;
    if(g.face<1.5){
        float2 pane=g.local.xy;
        if(g.face>.5 && u[4]==4. && u[11]>0.){
            c=rearInsert(rear,float2(-pane.x,pane.y),env);
        } else c=jewel(tex,float2(g.face>.5 && u[4]==4. ? -pane.x:pane.x,pane.y),u[5]);
        if(u[4]==4.) c*=bulletShadow(float2(g.face>.5 ? -pane.x:pane.x,pane.y),u);
        float slant=r.x-.42*r.y;
        float highlight=smoothstep(.29,.31,slant)*(1.-smoothstep(.32,.64,slant));
        float gloss=smoothstep(.0,.26,abs(n.x)+abs(n.y));
        c+=gloss*(highlight*.13*plastic+.036*env);
    }else{
        // Clear front lip, narrow closing seam, dark tray and rear lip.
        float z=(g.local.z+.080)/.16;
        float along=g.face<3.5 ? g.local.y : g.local.x/caseWidth;
        float line=.5+.5*cos(17.*along+3.*r.x);
        float ridge=exp(-abs(z-.045)*44.)+exp(-abs(z-.955)*54.)+.7*exp(-abs(z-.62)*47.);
        float3 spine=art(tex,float2(.015,.5+.5*along),u[5],4.);
        c=spine*.19+env*.16+plastic*(.044+.047*line);
        c*=1.-.85*exp(-abs(z-.54)*36.);
        c+=plastic*ridge*(.32+.41*line)+.095*env*smoothstep(.66,.79,z);
        c+=.14*plastic*exp(-abs(abs(along)-.91)*130.);
    }
    c*=1.-u[6]*.73*smoothstep(.26,.52,abs(g.position.y/u[1]-.5));
    return float4(c,1.);
}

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

// Project the estimated relief into the printed insert. The outer margin
// is pinned to the sleeve to prevent gaps when nearer surfaces move.
struct InsertPoint {float4 position [[position]];float2 uv;float light;};
float insertDepth(texture2d<float> map,float2 uv){
    constexpr sampler s(address::clamp_to_edge,filter::linear);
    return map.sample(s,uv,level(0.)).r;
}
vertex InsertPoint insertVertex(uint v [[vertex_id]],constant float4 &params [[buffer(0)]],
                                texture2d<float> map [[texture(0)]]){
    uint k=v%6,cell=v/6;
    float2 corner=float2(k==1||k==2||k==4,k==2||k==4||k==5);
    float2 uv=(float2(cell%160,cell/160)+corner)/160.;
    float2 stepUV=float2(.006,0.);
    float l=insertDepth(map,uv-stepUV),r=insertDepth(map,uv+stepUV);
    float top=insertDepth(map,uv-stepUV.yx),bottom=insertDepth(map,uv+stepUV.yx);
    float d=.5*insertDepth(map,uv)+.125*(l+r+top+bottom);
    float2 p=uv*2.-1.;
    float t=params.x, beat=params.z;
    float gain=params.y*(1.-smoothstep(.72,.995,max(abs(p.x),abs(p.y))));
    // Project the beat along the viewing axis, not the orbit direction.
    // The foreground pops forward, the far plane recedes slightly, and
    // the bevel and outer edge of the paper never move.
    float nearWeight=smoothstep(.23,.94,d);
    float push=gain*beat*mix(-.038,.27,nearWeight);
    float relief=gain*(d-.42)*.19;
    float z=relief+push;
    float2 eye=float2(.34*sin(t*1.12)+.18*sin(params.w),.21*sin(t*.87));
    float w=1.-relief*.25-push*.39;
    float2 projected=p+relief*eye+push*float2(.032,-.055);
    float3 n=normalize(float3((l-r)*3.,(top-bottom)*3.,1.));
    float3 light=normalize(float3(cos(.89*t),sin(.89*t),1.35));
    float shade=1.+gain*(.18*(dot(n,light)-light.z)+beat*.062*nearWeight);
    return InsertPoint{float4(projected*float2(1.,-1.),(.5-z)*w,w),uv,shade};
}
fragment float4 insertSurface(InsertPoint v [[stage_in]],texture2d<float> cover [[texture(0)]]){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    return float4(cover.sample(s,v.uv).rgb*v.light,1.);
}
