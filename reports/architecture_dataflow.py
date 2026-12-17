"""Draws reports/architecture_dataflow.{png,svg}: the chip's data flow for one timestep (analog blocks in blue).  python reports/architecture_dataflow.py"""
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
W,H=13.4,7.6
fig=plt.figure(figsize=(W,H),dpi=150); ax=fig.add_axes([0,0,1,1]); ax.set_xlim(0,W); ax.set_ylim(0,H); ax.axis('off')
GREY='#c9c9c3'; BLUE='#2f6fd6'; FILL='#e6eefb'; TXT='#1a1a1a'; SUB='#5c5c5c'; ARR='#b8b8b0'
def box(x,y,t,s,analog=False,w=2.95,h=1.28):
    ax.add_patch(FancyBboxPatch((x,y),w,h,boxstyle='round,pad=0,rounding_size=0.14',lw=2.2 if analog else 1.6,ec=BLUE if analog else GREY,fc=FILL if analog else 'white'))
    ax.text(x+0.22,y+h-0.36,t,fontsize=15,fontweight='bold',color=TXT,va='center',family='DejaVu Sans')
    for i,l in enumerate(s): ax.text(x+0.22,y+h-0.78-0.3*i,l,fontsize=12.5,color=SUB,va='center',family='DejaVu Sans')
    return (x,y,w,h)
def arr(p,q,rad=0.0,label=None,lp=None):
    ax.add_patch(FancyArrowPatch(p,q,arrowstyle='-|>',mutation_scale=14,lw=1.6,color=ARR,connectionstyle=f'arc3,rad={rad}'))
    if label: ax.text(*lp,label,fontsize=11,color=SUB,ha='center',va='center',style='italic')
ax.text(0.42,7.05,'Events become counts; ReRAM arrays multiply and compare; digital logic counts and decides',fontsize=17,fontweight='bold',color=TXT,family='DejaVu Sans')
xs=[0.42,3.64,6.86,10.08]; y1,y2,y3=5.05,2.9,0.95
b1=box(xs[0],y1,'Event camera',['brighter / darker','pixel events (AER)'])
b2=box(xs[1],y1,'512 counters',['3 lanes, ping-pong','24 small SRAMs'])
b3=box(xs[2],y1,'Read dispatcher',['up to 5 active rows','per bit-plane read'])
b4=box(xs[3],y1,'ReRAM crossbar',['512 x 160 / 320 2T2R','SNN weights in memory'],True)
b8=box(xs[3],y2,'Sense front-end',['40 / 80 shared channels','level 0-5 per column'],True)
b7=box(xs[2],y2,'Neurons',['shift-add bit-planes','20 / 40 integrate-and-fire'])
b6=box(xs[1],y2,'HDC scoring',['agree = n - |s| - |c| + 2q','class scores, top-2'])
b5=box(xs[0],y2,'Predicted class',['after 100 timesteps','highest score wins'])
b9=box(xs[1],y3,'ReRAM class array',['class hypervectors','read by spiking rows'],True)
for a,b in ((b1,b2),(b2,b3),(b3,b4)): arr((a[0]+a[2],a[1]+a[3]/2),(b[0]-0.02,b[1]+b[3]/2))
arr((b4[0]+b4[2]/2,b4[1]),(b8[0]+b8[2]/2,b8[1]+b8[3]+0.02))
arr((b8[0],b8[1]+b8[3]/2),(b7[0]+b7[2]+0.02,b7[1]+b7[3]/2))
arr((b7[0]+0.5,b7[1]),(b9[0]+b9[2]-0.3,b9[1]+b9[3]+0.02))
ax.text(b7[0]+0.15,b7[1]-0.42,'spike vector',fontsize=11,color=SUB,ha='left',style='italic')
arr((b9[0]+b9[2]*0.35,b9[1]+b9[3]),(b6[0]+b6[2]*0.35,b6[1]-0.02))
ax.text(b9[0]+b9[2]*0.35-0.1,b9[1]+b9[3]+0.31,'q per class',fontsize=11,color=SUB,ha='right',style='italic')
ax.add_patch(FancyArrowPatch((b9[0]+b9[2],b9[1]+b9[3]*0.4),(b8[0]+b8[2]*0.5,b8[1]-0.02),arrowstyle='<|-|>',mutation_scale=12,lw=1.5,color=BLUE,ls=(0,(4,3)),connectionstyle='arc3,rad=0.18'))
ax.text(8.6,1.62,'shares the crossbar\'s sense channels',fontsize=11,color=BLUE,ha='center',style='italic',rotation=14)
arr((b6[0],b6[1]+b6[3]/2),(b5[0]+b5[2]+0.02,b5[1]+b5[3]/2))
ax.add_patch(FancyBboxPatch((0.45,0.42),0.32,0.32,boxstyle='round,pad=0,rounding_size=0.06',lw=2,ec=BLUE,fc=FILL))
ax.text(0.95,0.58,'analog (ReRAM and sensing); all other blocks are digital.  Values given as a / b are small chip / large chip.',fontsize=12.5,color=SUB,va='center')
out=str(Path(__file__).with_suffix(''))
fig.savefig(out+'.png',dpi=150,facecolor='white'); fig.savefig(out+'.svg',facecolor='white')
