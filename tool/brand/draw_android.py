# Draws the Android launcher icons, TV banner and start-up mark from the logo's curves (the same as make-banner.ps1).
# Usage: python3 tool/brand/draw_android.py banner <out.png> <font.ttf> | icon <out.png> <font.ttf> <size> | mark <out.png> <font.ttf> <size>
import sys
from PIL import Image, ImageDraw, ImageFont
GOLD=(0xC9,0xA4,0x5C,255); DARK=(0x05,0x06,0x0A,255)
def bez(p0,p1,p2,p3,n=24):
    return [(((1-t)**3)*p0[0]+3*((1-t)**2)*t*p1[0]+3*(1-t)*t*t*p2[0]+t**3*p3[0],((1-t)**3)*p0[1]+3*((1-t)**2)*t*p1[1]+3*(1-t)*t*t*p2[1]+t**3*p3[1]) for t in [i/n for i in range(n+1)]]
def mark(d,x,y,size,ss):
    f=lambda pts:[((x+px*size/100)*ss,(y+py*size/100)*ss) for px,py in pts]
    star=bez((50,6),(52,27),(54,33),(70,35))+bez((70,35),(54,37),(52,43),(50,56))+bez((50,56),(48,43),(46,37),(30,35))+bez((30,35),(46,33),(48,27),(50,6))
    d.polygon(f(star),fill=GOLD)
    h=bez((6,64),(35.33,61.33),(64.67,61.33),(94,64))+bez((94,64),(64.67,66.67),(35.33,66.67),(6,64))
    d.polygon(f(h),fill=GOLD)
    w=4.5*size/100*ss
    for ly,hw in [(72,12),(79,8),(86,4.5),(93,1.5)]:
        a=f([(50-hw,ly),(50+hw,ly)])
        d.line(a,fill=GOLD,width=max(1,round(w)))
        for c in a: d.ellipse([c[0]-w/2,c[1]-w/2,c[0]+w/2,c[1]+w/2],fill=GOLD)
def canvas(W,H,bg,ss=4):
    im=Image.new('RGBA',(W*ss,H*ss),bg); return im,ImageDraw.Draw(im)
def done(im,W,H,out): im.resize((W,H),Image.LANCZOS).save(out)
kind,out=sys.argv[1],sys.argv[2]; font=sys.argv[3] if len(sys.argv)>3 else None
ss=4
if kind=='banner':
    W,H=320,180; im,d=canvas(W,H,DARK)
    m=H*0.42; fnt=ImageFont.truetype(font,int(H*0.17*ss)); track=H*0.17*0.21*ss
    ws=[d.textlength(c,font=fnt) for c in 'VESPER']; tw=sum(ws)+track*5
    gap=m*0.3; x=(W-(m+gap+tw/ss))/2
    mark(d,x,(H-m)/2,m,ss)
    tx=(x+m+gap)*ss; asc,desc=fnt.getmetrics(); ty=H*ss/2-(asc+desc)/2
    for c,wc in zip('VESPER',ws): d.text((tx,ty),c,font=fnt,fill=GOLD); tx+=wc+track
    done(im,W,H,out)
elif kind=='icon':
    S=int(sys.argv[4]); im,d=canvas(S,S,(0,0,0,0))
    r=S*0.22*ss; d.rounded_rectangle([0,0,S*ss-1,S*ss-1],radius=r,fill=DARK)
    m=S*0.74; mark(d,(S-m)/2,(S-m)/2+S*0.02,m,ss); done(im,S,S,out)
elif kind=='mark':
    S=int(sys.argv[4]); im,d=canvas(S,S,(0,0,0,0)); mark(d,0,0,S,ss); done(im,S,S,out)
