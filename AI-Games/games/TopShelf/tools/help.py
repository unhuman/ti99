"""help.py -- the instruction pages (title screen, I).  A line: row, column, colour, text.  28 columns, 2-29."""
H,K,T,G=0x4F,0x6F,0x1F,0xCF                                      # heading, button, text, note: ink on white
def man(x,y,d,col,ring=False,s=0): return ([(y+3,x,57*4,13)] if ring else [])+[(y,x,(d*4+s*2)*4,col),(y,x,(d*4+s*2+1)*4,1)]
PAGES=[
('GETTING STARTED',[
 (4,K,'1 2 3'),(4,T,'       THE COMPUTER\'S SKILL'),
 (5,K,'4 5 6'),(5,T,'       THE GAME\'S SPEED'),
 (6,T,'       THE STICK WORKS TOO'),
 (8,K,'I'),(8,T,'       THESE PAGES'),
 (9,K,'FIRE'),(9,T,'       GO TO THE TEAMS'),
 (11,H,'ON THE TEAM SCREEN'),
 (12,K,'LEFT RIGHT'),(12,T,'            PICK A TEAM'),
 (13,K,'UP DOWN'),(13,T,'            PERIOD LENGTH'),
 (14,K,'FIRE'),(14,T,'            READY'),
 (16,T,'THEN PICK THE OTHER TEAM.'),
 (18,H,'TWO PLAYERS'),
 (19,T,'PLAYER 2 PRESSES FIRE ON'),(20,T,'THE TEAM SCREEN TO JOIN.')],[]),
('CONTROLS',[
 (4,T,'YOU ARE THE MAN WITH THE'),(5,T,'RING. IT MOVES BY ITSELF'),(6,T,'TO WHOEVER GETS THE PUCK.'),
 (8,H,'            PLAYER 1  2'),
 (10,K,'JOYSTICK'),(10,T,'               1  2'),
 (11,K,'UP'),(11,T,'               E  I'),
 (12,K,'LEFT'),(12,T,'               S  J'),
 (13,K,'RIGHT'),(13,T,'               D  K'),
 (14,K,'DOWN'),(14,T,'               X  M'),
 (15,K,'FIRE'),(15,T,'               Q  Y'),
 (17,K,'P'),(17,T,'            PAUSE'),
 (18,K,'FCTN 8, 9'),(18,T,'            BACK TO TITLE'),
 ],man(228,54,6,4,True)),
('WITH THE PUCK',[
 (4,K,'TAP FIRE'),(5,T,'PASS THE WAY THE STICK IS.'),
 (7,K,'HOLD FIRE, LET GO'),(8,T,'SHOOT. LONGER IS HARDER.'),(9,T,'LEFT OR RIGHT PICKS THE'),(10,T,'CORNER OF THE NET.'),
 (12,K,'HOLD FIRE AS A PASS COMES'),(13,T,'SHOOT THE MOMENT IT ARRIVES.'),
 (15,K,'YOUR GOALIE HAS IT'),(16,T,'FIRE PASSES FOR HIM. STICK'),(17,T,'IN THE MIDDLE PICKS THE MAN'),(18,T,'WHO IS MOST OPEN. HE PASSES'),(19,T,'BY HIMSELF AFTER 3 SECONDS.')],
 man(224,50,6,8,True)+[(63,217,56*4,1)]),
('WITHOUT THE PUCK',[
 (4,K,'FIRE NEXT TO AN OPPONENT'),(5,T,'CHECK HIM. HE GOES DOWN AND'),(6,T,'LOSES THE PUCK.'),
 (8,K,'FIRE ANYWHERE ELSE'),(9,T,'SWITCH TO YOUR MAN NEAREST'),(10,T,'THE PUCK.'),
 (12,K,'FACEOFFS'),(13,T,'PRESS FIRE AS THE REFEREE'),(14,T,'DROPS THE PUCK. THE FASTER'),(15,T,'MAN WINS IT. TOO EARLY AND'),(16,T,'YOU MUST WAIT TO TRY AGAIN.'),
 (18,T,'YOUR GOALIE STOPS SHOTS'),(19,T,'BY HIMSELF.')],
 man(140,79,2,4)+man(162,79,6,8)+[(90,151,56*4,1)]),
('OFFSIDE AND ICING',[
 (4,K,'OFFSIDE'),(5,T,'THE PUCK MUST CROSS THE BLUE'),(6,T,'LINE BEFORE YOU DO. THE MAN'),(7,T,'WITH THE RING IS UP TO YOU,'),(8,T,'THE OTHERS TAKE CARE.'),
 (10,K,'DELAYED OFFSIDE'),(11,T,'YOU SENT THE PUCK IN TOO'),(12,T,'EARLY. STAY OFF IT UNTIL ALL'),(13,T,'OF YOU ARE BACK OUT.'),
 (15,K,'ICING'),(16,T,'DO NOT SEND THE PUCK FROM'),(17,T,'YOUR HALF OVER THE FAR GOAL'),(18,T,'LINE. A TEAM THAT IS A MAN'),(19,T,'SHORT MAY DO IT.')],[]),
('PENALTIES AND TIME',[
 (4,K,'TOO ROUGH'),(5,T,'TOO MANY CHECKS IN A SHORT'),(6,T,'TIME GET YOU A WARNING, THEN'),(7,T,'A PENALTY. HITS ON MEN WHO'),(8,T,'DO NOT HAVE THE PUCK COUNT'),(9,T,'MORE. WAIT AND IT COOLS OFF.'),
 (11,K,'PENALTY'),(12,T,'YOU ARE A MAN SHORT FOR 30'),(13,T,'SECONDS, OR UNTIL THE OTHER'),(14,T,'TEAM SCORES.'),
 (16,K,'THREE PERIODS'),(17,T,'THE TEAMS CHANGE ENDS EACH'),(18,T,'TIME. TIED AFTER THREE: THE'),(19,T,'NEXT GOAL WINS.')],[])]
def lines(i):
    t,l,_=PAGES[i]; n=len(PAGES); f='ANY KEY NEXT PAGE' if i<n-1 else 'ANY KEY TO TITLE'
    r=[(1,2,H,t),(1,27,G,'%d/%d'%(i+1,n))]
    for y,c,s in l: r.append((y,2+len(s)-len(s.lstrip()),c,s.strip()))
    return r+[(22,2,G,f)]+([(22,21,G,'LEFT BACK')] if i else [])
def blob(i,font):
    b=bytearray(); used=[[0]*32 for _ in range(24)]
    for y,x,c,s in lines(i):
        assert 2<=x and x+len(s)<=30,(i,y,s,x+len(s))
        for k,ch in enumerate(s): assert ch==' ' or ch in font,(ch,s); assert not used[y][x+k],('overlap',i,y,s); used[y][x+k]=1
        b+=bytes([y,x,c])+s.encode()+b'\0'
    b.append(255)
    for e in PAGES[i][2]: b+=bytes(e)
    b.append(0xD0); return bytes(b)
