import socket,time,re,sys

class Telnet:
    def __init__(self, host='192.168.1.1', port=23):
        self.s=socket.create_connection((host,port),timeout=5); self.s.settimeout(1.5)
        time.sleep(0.3); self.read()
    def read(self, idle=0.5):
        out=b''; t=time.time()
        while time.time()-t < idle:
            try:
                d=self.s.recv(65536)
                if not d: break
                out+=d; t=time.time()
            except socket.timeout: continue
        return out
    def cmd(self,c,wait=.4):
        self.s.sendall(c.encode()+b'\n'); time.sleep(wait); return self.read()
    def close(self): self.s.close()

if __name__=='__main__':
    t=Telnet()
    for c in sys.argv[1:]:
        print('\n$ '+c)
        print(t.cmd(c).decode('utf-8','replace')[:5000])
    t.close()
