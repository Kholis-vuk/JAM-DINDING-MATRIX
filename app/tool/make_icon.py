import cairocffi as cairo, math, sys

# angka 3x5 (baris atas -> bawah, tiap baris 3 bit)
D = {
 '1': ["010","110","010","010","111"],
 '2': ["111","001","111","100","111"],
 '3': ["111","001","111","001","111"],
 '0': ["111","101","101","101","111"],
}
def pattern(text):
    cols=[]
    for i,ch in enumerate(text):
        if ch==':':
            cols.append([0,1,0,1,0])
        else:
            g=D[ch]
            for c in range(3): cols.append([int(g[r][c]) for r in range(5)])
        if i<len(text)-1: cols.append([0]*5)
    return cols

def draw(ctx, S, full_bg=True, fg=True, inset=0.0):
    # S = ukuran kanvas, inset = margin konten (untuk adaptive icon)
    if full_bg:
        g=cairo.LinearGradient(0,0,S,S)
        g.add_color_stop_rgb(0, 0x1E/255,0x88/255,0xE5/255)
        g.add_color_stop_rgb(1, 0x0D/255,0x47/255,0xA1/255)
        ctx.set_source(g); ctx.paint()
        # kilau halus
        rg=cairo.RadialGradient(S*0.3,S*0.2,0,S*0.3,S*0.2,S*0.8)
        rg.add_color_stop_rgba(0,1,1,1,0.18); rg.add_color_stop_rgba(1,1,1,1,0)
        ctx.set_source(rg); ctx.paint()
    if not fg: return
    C=S*(1-2*inset); ox=S*inset; oy=S*inset
    # panel layar
    pw, ph = C*0.80, C*0.40
    px, py = ox+(C-pw)/2, oy+(C-ph)/2
    r = C*0.06
    def rrect(x,y,w,h,r):
        ctx.new_sub_path()
        ctx.arc(x+w-r,y+r,r,-math.pi/2,0); ctx.arc(x+w-r,y+h-r,r,0,math.pi/2)
        ctx.arc(x+r,y+h-r,r,math.pi/2,math.pi); ctx.arc(x+r,y+r,r,math.pi,1.5*math.pi); ctx.close_path()
    rrect(px,py,pw,ph,r); ctx.set_source_rgba(0.02,0.10,0.28,0.55); ctx.fill_preserve()
    ctx.set_line_width(C*0.022); ctx.set_source_rgb(1,1,1); ctx.stroke()
    # titik matriks
    cols=pattern("12:30"); nC=len(cols)+2; nR=7
    cell=min((pw*0.90)/nC,(ph*0.86)/nR)
    gx=px+(pw-cell*nC)/2; gy=py+(ph-cell*nR)/2
    for c in range(nC):
        for rr in range(nR):
            on = 1<=c<=len(cols) and 1<=rr<=5 and cols[c-1][rr-1]
            cx=gx+(c+0.5)*cell; cy=gy+(rr+0.5)*cell
            ctx.arc(cx,cy,cell*0.38,0,2*math.pi)
            if on: ctx.set_source_rgb(1,1,1)
            else: ctx.set_source_rgba(1,1,1,0.13)
            ctx.fill()
    # bulan sabit kecil (digambar di surface terpisah agar lubangnya transparan)
    mx,my,mr = px+pw-C*0.10, py-C*0.09, C*0.06
    ms=cairo.ImageSurface(cairo.FORMAT_ARGB32,int(S),int(S)); mc=cairo.Context(ms)
    mc.arc(mx,my,mr,0,2*math.pi); mc.set_source_rgb(1,1,1); mc.fill()
    mc.set_operator(cairo.OPERATOR_CLEAR); mc.arc(mx+mr*0.45,my-mr*0.28,mr*0.85,0,2*math.pi); mc.fill()
    ctx.set_source_surface(ms,0,0); ctx.paint()
    # bintang kecil
    sx,sy,sr=mx-mr*1.6,my+mr*0.1,mr*0.28
    ctx.move_to(sx,sy-sr)
    for k in range(1,10):
        a=-math.pi/2+k*math.pi/5; rad=sr if k%2==0 else sr*0.45
        ctx.line_to(sx+rad*math.cos(a), sy+rad*math.sin(a))
    ctx.close_path(); ctx.set_source_rgb(1,1,1); ctx.fill()
    # kaki jam / dudukan
    ctx.set_source_rgba(1,1,1,0.85)
    bw=pw*0.30; rrect(px+(pw-bw)/2, py+ph+C*0.045, bw, C*0.035, C*0.017); ctx.fill()

def save(path,S,**kw):
    surf=cairo.ImageSurface(cairo.FORMAT_ARGB32,S,S); ctx=cairo.Context(surf)
    draw(ctx,S,**kw); surf.write_to_png(path)

save('icon_1024.png',1024)                                 # ikon penuh (legacy)
save('fg_1024.png',1024,full_bg=False,inset=0.16)            # adaptive foreground (safe zone)
save('bg_1024.png',1024,fg=False)                            # adaptive background
