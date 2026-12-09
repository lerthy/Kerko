vo=[('l1', 0.34, 3.24), ('l2', 3.79, 1.94), ('l3', 6.44, 2.38), ('l4', 9.2, 2.36), ('l5', 12.19, 2.51), ('l6', 15.18, 2.19), ('l7', 17.94, 1.74), ('l8', 20.12, 1.38), ('l9', 21.85, 1.89), ('l10', 24.15, 2.32), ('l11', 26.68, 3.62), ('l12', 31.05, 2.3), ('l13', 34.27, 2.38)]
K=1.15
cuts=[round(c*K,2) for c in [3.0,5.4,7.8,10.4,13.0,15.4,19.3,21.0,23.0,27.0,29.6]]
audio=""
for n,t,d in vo: audio+=f'<audio id="vo_{n}" class="clip" src="assets/voice/{n}.wav" data-start="{t}" data-duration="{d-0.01:.2f}" data-volume="1" data-track-index="20"></audio>\n'
audio+='<audio id="m1" class="clip" src="assets/bgm/ad.mp3" data-start="0" data-duration="30" data-volume="0.17" data-fade-in="1" data-track-index="21"></audio>\n<audio id="m2" class="clip" src="assets/bgm/ad.mp3" data-start="30" data-duration="10.25" data-media-start="15" data-volume="0.17" data-fade-out="2" data-track-index="21"></audio>\n'
fx=[] # (name,peak_time,peak_in_file,vol,dur,media_start)
wh=[("whoosh-short",.162),("whoosh",.162)]
for i,c in enumerate(cuts):
    n,p=wh[i%2]; fx.append((n,c/K,p,0.75,0.6,0))
fx.append(("whoosh-cinematic",3.95,2.503,0.30,2.4,1.2))   # swell into the logo
fx.append(("impact-bass-1",3.95,.073,0.42,2.0,0))
fx.append(("sparkle",6.25,.027,0.30,1.8,0))                # hero send button
fx.append(("click",9.55,.073,1.5,0.4,0))                   # tap create
fx.append(("pop",10.95,.12,1.3,0.7,0)); fx.append(("ping",11.5,.324,1.4,1.3,0))
fx.append(("notification",19.35,.229,1.1,2.4,0))
fx.append(("sparkle",19.7,.027,0.25,1.8,0))
fx.append(("pop",24.1,.12,1.3,0.7,0)); fx.append(("ping",24.7,.324,1.4,1.3,0))
fx.append(("pop",27.5,.12,1.3,0.7,0))
fx.append(("chime",31.0,.418,1.5,2.4,0))
fx=[(n,round(t*K,2),p,v,d,ms) for (n,t,p,v,d,ms) in fx]
fx=[(n,(21.7 if n=="notification" else t),p,v,d,ms) for (n,t,p,v,d,ms) in fx]
fx.sort(key=lambda x:x[1])
lanes=[[],[]]
for k,(n,t,p,v,d,ms) in enumerate(fx):
    st=max(0,t-(p-ms)+0.03)
    # alternate lanes to avoid same-lane overlap
    lane=22+(k%4)
    audio+=f'<audio id="fx{k}" class="clip" src="assets/sfx/{n}.mp3" data-start="{st:.2f}" data-duration="{d}" data-media-start="{ms}" data-volume="{v}" data-track-index="{lane}"></audio>\n'
html=open('../adsrc/tpl.html').read().replace('@@AUDIO@@',audio).replace('@@CUTS@@',str(cuts))
open('../kerko-ad/index.html','w').write(html)
