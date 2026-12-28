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
