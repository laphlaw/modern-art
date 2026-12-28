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
