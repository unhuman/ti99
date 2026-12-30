* decimal ADC and SBC: A in R1 high, the operand in R5 high, carry in the status register. R5 low 0, R1 low 0 after
BCDADC STST R0
       SRL  R0,12
       ANDI R0,1
       SRL  R1,8
       SRL  R5,8
       MOV  R1,R14
       ANDI R14,15
       MOV  R5,R15
       ANDI R15,15
       A    R15,R14
       A    R0,R14
       A    R5,R1
       A    R0,R1
       CI   R14,10
       JL   BA1
       AI   R1,6
BA1    CI   R1,>A0
       JL   BA2
       AI   R1,>60
BA2    CLR  R5
       SLA  R1,8
       RT
BCDSBC STST R0
       SRL  R0,12
       ANDI R0,1
       DEC  R0
       SRL  R1,8
       SRL  R5,8
       MOV  R1,R14
       ANDI R14,15
       MOV  R5,R15
       ANDI R15,15
       S    R15,R14
       A    R0,R14
       S    R5,R1
       A    R0,R1
       MOV  R1,R15
       MOV  R14,R14
       JLT  BS1
       JMP  BS2
BS1    AI   R1,-6
BS2    MOV  R15,R15
       JLT  BS3
       JMP  BS4
BS3    AI   R1,->60
BS4    AI   R1,>100
       CLR  R5
       SLA  R1,8
       RT
