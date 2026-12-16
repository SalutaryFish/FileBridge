# Opens Claude Code the way a person would, in a terminal, and times the first screen.
import os,pty,sys,time,select,re,fcntl,termios,struct
t=time.time(); pid,fd=pty.fork()
if pid==0: os.execvp(sys.argv[1],sys.argv[1:])
fcntl.ioctl(fd,termios.TIOCSWINSZ,struct.pack('HHHH',40,80,0,0)); buf=b''; seen=end=None; s=''
while time.time()-t<75:
    r,_,_=select.select([fd],[],[],1)
    if r:
        try: buf+=os.read(fd,65536)
        except OSError: break
    s=re.sub(rb'\x1b\[[0-9;?]*[a-zA-Z]|\x1b[()][A-B0]|\x1b\][^\x07]*\x07',b' ',buf).decode(errors='replace')
    if seen is None and re.search(r'(?i)welcome|choose|theme|trust|log ?in',s): seen=round(time.time()-t,1); end=time.time()+6
    if seen and time.time()>end: break
print('first screen after',seen,'s'); print(re.sub(r'\s+',' ',s)[:900])
try: os.kill(pid,9)
except OSError: pass
