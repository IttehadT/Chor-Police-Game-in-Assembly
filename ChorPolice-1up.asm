; ============================================================================
;                         CHOR POLICE   /   FIVE SLIPS
;                         CSE341  -  EMU8086  -  EXE
; ============================================================================
; Open this file in EMU8086, select Emulate and Run at full speed.
; One keyboard, five people. Only the named player looks during a private turn.
; Click a coloured button or type its bracketed key. Click a CHOOSE card or press
; its number. Use Backspace to edit a name and Enter to save it.
;
; Layout of the program
;   1. Small drawing macros, data, MAIN and shared screen procedures
;   2. Features 1 to 6 in numerical order. MAIN calls the match controller.
;   3. Feature 6 calls the other features in the order used during play.
;
; Internal seats 0..4 are shown as 1..5. A seat owns its name, score and token.
; Roles use 0 Babu, 1 Daroga, 2 Police, 3 Dakat, 4 Chor. Value 5 means no pick.
; A word score uses TWO bytes, so the word offset is seat + seat.
; All graphics are coloured text cells. No include files or external assets.
;
; Lab I/O and approved interrupts
;   INT 10h  Video mode, text cursor, coloured rectangles and labels
;   INT 16h  Keyboard polling and non-echoed key input
;   INT 1Ah  BIOS clock ticks used when shuffling the five roles
;   INT 33h  Mouse initialization, display and left-click coordinates
;   INT 21h  Return to DOS using the supplied lab template
;
; Test scope. Two full matches ran as 16-bit machine code after adapting
; assembler syntax for the test harness. BIOS, mouse and DOS services were
; simulated. Native EMU8086 compilation and its actual mouse remain unverified.
; ============================================================================

.MODEL SMALL

; Paint a rectangle
PaintBox MACRO yTop, xLeft, yEnd, xEnd, shade  ; Shared by Features 1-6
    PUSH BX
    PUSH CX
    MOV CH, yTop   ; Upper row
    MOV CL, xLeft  ; Left col
    MOV DH, yEnd   ; Lower row
    MOV DL, xEnd   ; Right col
    MOV BH, shade   ; Background and foreground colours
    CALL ClearArea  ; drawing the box
    POP CX
    POP BX
ENDM

; printing a text

InkText MACRO yPos, xPos, shade, phrase       ; Shared by Features 1-6
    PUSH BX
    PUSH SI
    MOV DH, yPos; row
    MOV DL, xPos;col
    MOV BL, shade;color
    LEA SI, phrase; SI, address of the text
    CALL PrintLine
    POP SI
    POP BX
ENDM

;It creates one button in one line of code
; position, colour, text and shortcut key..
KeyBox MACRO yPos, xPos, shade, phrase, kCode ; Shared by Features 1-6
    PUSH BX
    PUSH SI
    MOV DH, yPos;row
    MOV DL, xPos;colk
    MOV BL, shade;color
    LEA SI, phrase; button text
    MOV AL, kCode; shortcut
    CALL MakeButton
    POP SI
    POP BX
ENDM

; Clear the old page and start a fresh one, Refresh
NewPage MACRO heading  ; Shared by Features 1-6
    CALL StartPage
    PUSH BX
    PUSH SI
    MOV DH, 0  ;top row
    MOV BL, 1Fh ; color
    LEA SI, heading ; title
    CALL CentreText 
    POP SI
    POP BX
ENDM

; print a player's name when given the seat number.

SeatName MACRO yPos, xPos, shade, playerId    ; Features 1, 2, 4, 5, 6
    PUSH BX
    MOV AL, playerId ; seat
    MOV DH, yPos
    MOV DL, xPos
    MOV BL, shade
    CALL PrintName
    POP BX
ENDM

; print a role name,Slots 0..4 contain roles and 5..8 contain table labels

RoleText MACRO yPos, xPos, shade, roleId      ; Features 1, 2, 3, 4, 5
    PUSH BX
    MOV AL, roleId ; role
    MOV DH, yPos
    MOV DL, xPos
    MOV BL, shade
    CALL PrintRole
    POP BX
ENDM

; loads the values for PrintDigit
DigitAt MACRO yPos, xPos, shade, digitValue   ; Features 1, 2, 4, 5, 6
    PUSH BX
    MOV AL, digitValue
    MOV DH, yPos ;row
    MOV DL, xPos ; col
    MOV BL, shade ; color
    CALL PrintDigit
    POP BX
ENDM

; Show the purchase result on the investigation page or on a saved recap.
; qValue and aValue can come from this round or from the history stack.
ClueLine MACRO yPos, qValue, aValue           ; Features 3 and 5
    MOV AL, qValue
    MOV AH, aValue
    MOV DH, yPos
    CALL PrintClue
ENDM

; Convert any byte seat ID to a word-array offset. The result register can
; be BX, SI or DI. This small macro avoids repeating the same calculation.
WordSlot MACRO indexReg, seatValue             ; Features 5 and 6
    MOV AL, seatValue                ; Load the seat ID (0..4)
    MOV AH, 0                        ; Extend it to a word in AX
    ADD AX, AX                       ; Double the ID for a two-byte score
    MOV indexReg, AX                 ; Use the register parameter only once
ENDM

; Print a signed score with the last digit at the requested column. Get the
; value before writing BL, since the caller can use BX in the address.
ScoreAt MACRO yPos, xLast, shade, amount       ; Features 5 and 6
    PUSH BX
    MOV AX, amount
    MOV DH, yPos
    MOV DL, xLast
    MOV BL, shade
    CALL PrintScore
    POP BX
ENDM

.STACK 100H
.DATA
; --------------------- Shared display and input data ------------------------
; Text colour uses two hex digits. For example 1Eh means blue background (1)
; with bright yellow text (E). A leading zero keeps A..F hex values numeric.
sBrand      DB 17,'  CHOR  /  POLICE'
sMatch      DB 11,'ROUND 0 / 5'
sIntro      DB 12,'FIVE PLAYERS'
sFooter     DB 33,'  THE FIVE SLIP GAME   /   CSE341'
sMouse      DB 29,'LEFT CLICK  OR  USE [KEY]    '
sKeys       DB 26,'KEYBOARD  /  USE [KEY]    '
sInvalid    DB 51,'Choose a button or a seat with brackets. Try again.'
oneChar     DB 1,'0'                 ; One digit, with a length byte
roundNo     DB 0                     ; Zero on the registration page
mouseOK     DB 0                     ; Zero keeps keyboard only play available
clickY      DB 0
clickX      DB 0

; Each slot describes one clickable rectangle. Even the largest menu fits
; in eight slots. Only the first zoneCount slots belong to the current page.
zoneCount   DW 0
zoneKey     DB 8 dup(0)
zoneTop     DB 8 dup(0)
zoneLeft    DB 8 dup(0)
zoneBottom  DB 8 dup(0)
zoneRight   DB 8 dup(0)

;  Feature 1  permanent seats 
names       DB 80 dup(0) ; 5 slots of 15 characters
roles       DB 5 dup(0)  ; Indexed by seat
babuSeat    DB 5 ; 0 to 4 is for seat
policeSeat  DB 5
darogaSeat  DB 5

roleWords   DB 4,'BABU',0,0,0; Each entry is eight bytes
            DB 6,'DAROGA',0
            DB 6,'POLICE',0
            DB 5,'DAKAT',0,0
            DB 4,'CHOR',0,0,0
            DB 6,'HIDDEN',0
            DB 6,'CHOOSE',0
            DB 6,'LOCKED',0
            DB 3,'YOU',0,0,0,0

;  Features 2-5  round table

seatY       DB 4,9,16,16,9 ;row   each card, 22 col wide
seatX       DB 29,56,48,10,2 ;col
rimLeft     DB 35,32,30,29,28,29,30,32,35
seatBadge   DB 3,'[1]'               ; Brackets -- whole card is clickable
seatNum     DB 3,'#1 '               ; seat--labels only
tableMode   DB 0                     ; 0 order, 1 police, 2 challenge, 3 reveal
seatState   DB 0                     ; level under name
cardTone    DB 0                     ; Same colour-- every non-selectable seat
labelTone   DB 0                     
cardRow     DB 0
cardCol     DB 0
wantedRole  DB 5 ; 3 or 4 after Babu gives the order
wantedSeat  DB 5
policePick  DB 5
sTable      DB 10,'FIVE SLIPS'
sTableAsk   DB 15,'Choose a target'
sWanted     DB 6,'WANTED'
sPick       DB 13,'Police pick #'

; Feature 1 / setup and draw 
currentSeat DB 0  ; who currently has the keyboard
shownSeat   DB 0  ; seat number of current person
editRow     DB 0
editCol     DB 0
privateRole DB 0
seed        DW 0   ; number for random values
sJoin       DB 19,'PLAYER REGISTRATION'
sLead       DB 52,'Five seats. Five rounds. One secret slip per player.'
sClockwise  DB 17,'CLOCKWISE SEATING'
sPlayer     DB 15,'PLAYER  /  SEAT'
sHint       DB 30,'Enter a name (1-15 characters)'
sCaret      DB 1,'_'
sEdit       DB 17,'Backspace to edit'
sSave       DB 21,'  [Enter] Save name  '
sBlank      DB 23,'A name cannot be empty.'
sTaken      DB 32,'That name is taken. Try another.'
sFull       DB 32,'15 characters max. Edit or save.'
sRuleA      DB 59,'Keep your seat for the whole match. Only your role changes.'
sRuleB      DB 61,'Pass the keyboard when asked. Look away during private turns.'
sPass       DB 15,'PRIVATE HANDOFF'
sPassTitle  DB 20,'PASS THE KEYBOARD TO'
sPassSeat   DB 4,'SEAT'
sPassHint   DB 32,'Everyone else, please look away.'
sReady      DB 20,'   [R] I am ready   '
sSlip       DB 16,'YOUR SECRET SLIP'
sOnly       DB 6,'SEAT 0'
sRoleTitle  DB 9,'YOUR ROLE'
sHide       DB 20,'  [H] Hide my slip  '
sKeep       DB 56,'Remember your role. Hide it before passing the keyboard.'

slipHint    DB 63,'    1000 points. Order Police to catch either Chor or Dakat.   '
            DB 63,'    600 points. One challenge per match gives +300 or -200.    '
            DB 63,'   800 for a correct arrest, 0 for a miss. A clue costs 150.   '
            DB 63,'   400 if not wanted. If wanted, score 800 for escaping or 0.  '
            DB 63,'  0 unless wanted and free. Escape as the target to score 800. '

; Feature 2 order and investigation

candidate   DB 5  ; Pending choice until police confirms
sOrder      DB 20,'BABU GIVES THE ORDER'
sOrderHelp  DB 38,'Babu, tell Police which role to catch.'
sChor       DB 22,'    [C] Catch Chor    '
sDakat      DB 22,'    [D] Catch Dakat   '
sSearch     DB 20,'POLICE INVESTIGATION'
sSearchHelp DB 55,'Police, click a teal seat or type its bracketed number.'
sNoClue     DB 49,'Pick a suspect or buy one clue before you decide.'
sBuy        DB 35,'  [C] Buy one clue  /  150 points  '
sConfirm    DB 15,'CONFIRM SUSPECT'
sIsThis     DB 21,'Lock this accusation?'
sNewPick    DB 34,'Spend your challenge on this seat?'
sLooking    DB 11,'WANTED ROLE'
sLock       DB 17,'   [L] Lock in   '
sSpend      DB 21,'   [L] Spend token   '
sBack       DB 14,'   [B] Back   '

; ------------------------- Feature 3 / one clue -----------------------------
clueId      DB 0                     ; 0 none, 1 Babu, 2 Police, 3 odd
clueAnswer  DB 0                     ; 0 means NO, 1 means YES
sCluePage   DB 12,'BUY ONE CLUE'
sClueIntro  DB 41,'Ask one question about the wanted player.'
sCluePrice  DB 50,'Choose a question to pay 150 points at settlement.'
sClueCost   DB 64,'The fee applies even after a miss. Your score can go below zero.'
sAskA       DB 38,'  [1]  Are they next to Babu?         '
sAskB       DB 38,'  [2]  Are they next to Police?       '
sAskC       DB 38,'  [3]  Are they in an odd seat?       '
sNoCharge   DB 29,'   [B] Back without buying   '
sClueUsed   DB 10,'CLUE  -150'
sNearA      DB 25,'Wanted seat next to Babu?'
sNearB      DB 27,'Wanted seat next to Police?'
sOdd        DB 28,'Wanted seat odd (1, 3 or 5)?'
sYes        DB 5,' YES '
sNo         DB 5,' NO  '
sPaid       DB 37,'Clue used. Choose a highlighted seat.'
sDidNotBuy  DB 26,'CLUE        None purchased'

; ---------------------- Feature 4 / private challenge -----------------------
tokenSpent  DB 5 dup(0)              ; One flag per seat, initialized once
challenge   DB 5                     ; No challenge this round until confirmed
sPrivate    DB 12,'PRIVATE TURN'
sNeutral    DB 22,'Your turn is complete.'
sPassKey    DB 16,'    [P] Pass    '
sSpent      DB 48,'You have already used your challenge this match.'
sChallenge  DB 16,'DAROGA CHALLENGE'
sOffer      DB 56,'Choose a different suspect or keep your challenge token.'
sRisk       DB 51,'Correct +300     Wrong -200     One token per match'
sHold       DB 31,'    [P] Pass and keep token    '
sGather     DB 11,'ALL PLAYERS'
sAllHere    DB 33,'All three private turns are over.'
sTogether   DB 36,'Everyone can look at the screen now.'
sOpen       DB 28,'    [V] Reveal all slips    '

; -------------------- Feature 5 / points and history ------------------------
basePoints  DW 1000,600,800,400,0    ; Babu, Daroga, Police, Dakat, Chor
gains       DW 5 dup(0)               ; Signed changes for one round
totals      DW 5 dup(0)               ; Signed cumulative scores by seat
numBuffer   DB 7 dup(0)               ; Count, minus sign and up to 5 digits
numLength   DB 0
numNegative DB 0

; One history record is 32 bytes. Five records take 160 bytes.
;    0..4  roles in seat order       5  wanted role       6  wanted seat
;       7  Police pick               8  question          9  answer
;      10  Daroga pick or 5         11  Daroga seat
;   12..21 five word gains       22..31 five word totals at that point
; historyTop is the next free byte. DI can browse backward separately.
historyStack DB 160 dup(0)
historyTop   DW 0
viewRound    DB 0
viewRow      DB 0
viewSeat     DB 0
sReveal     DB 18,'ALL SLIPS REVEALED'
sHitLine    DB 40,'CAUGHT!  Police found the wanted player.'
sMissLine   DB 43,'MISSED!  The wanted player gets 800 points.'
sToRecap    DB 22,'  [S] See settlement  '
sRecap      DB 16,'ROUND SETTLEMENT'
sPast       DB 13,'ROUND HISTORY'
sGoal       DB 6,'WANTED'
sHash       DB 1,'#'
sPickLabel  DB 13,'POLICE PICK #'
sCorrect    DB 8,' CAUGHT '
sWrong      DB 8,' MISSED '
sSeatCol    DB 4,'SEAT'
sNameCol    DB 6,'PLAYER'
sRoleCol    DB 4,'SLIP'
sGainCol    DB 5,'ROUND'
sTotalCol   DB 5,'TOTAL'
sChallengeR DB 6,'DAROGA'
sChPick     DB 17,'Challenged seat #'
sWinCh      DB 15,' CORRECT  +300 '
sLoseCh     DB 15,' WRONG    -200 '
sNotUsed    DB 23,'No challenge this round'
sNextScores DB 21,'    [T] Standings    '
sOlder      DB 21,'   [O] Older round   '
sFirst      DB 11,'First round'

; ----------------------- Feature 6 / league table ---------------------------
fixedIDs     DB 0,1,2,3,4             ; Never reordered
rankOrder    DB 5 dup(0)              ; Disposable copy for sorting
oldRanks     DB 5 dup(1)
ranks        DB 5 dup(1)              ; Everybody starts tied at zero points
movement     DB 5 dup(0)              ; Previous rank - current rank
bestRise     DB 0
placeNo      DB 0
lastPoints   DW 0
sStand      DB 20,'TOURNAMENT STANDINGS'
sFinal      DB 15,'FINAL STANDINGS'
sProgress   DB 41,'Five fixed seats   /   Highest total wins'
sWinner     DB 6,'WINNER'
sSeveral    DB 42,'SHARED WINNERS   /   All players at rank 1'
sPlaceCol   DB 4,'RANK'
sMoveCol    DB 6,'CHANGE'
sUp         DB 2,'UP'
sDown       DB 4,'DOWN'
sSame       DB 2,'--'
sTopRise    DB 8,'TOP RISE'
sCrown      DB 6,'WINNER'
sFirstRank  DB 60,'Round 1 sets the starting ranks. Movement begins next round.'
sNoRise     DB 30,'No player moved up this round.'
sRiseNote   DB 58,'TOP RISE marks the biggest climb since the previous round.'
sTieNote    DB 57,'Equal scores share a rank. The seating order stays fixed.'
sViewPast   DB 17,'   [H] History   '
sNextGame   DB 20,'   [N] Next round   '
sFinish     DB 18,'    [F] Finish    '

.CODE
; MAIN follows the lab template. DS accesses the game variables. ES is set
; to the same data segment so the BIOS can read our labels through ES:BP.
MAIN PROC
    MOV AX, @DATA
    MOV DS, AX
    MOV ES, AX
    CALL OpenScreen
    CALL RegisterPlayers ;Set the five permanent seats
    CALL PlayMatch      ; Feature 6. Coordinate the tournament
    MOV AX, 0003h      
    INT 10h         
    MOV AX, 4C00h  ;exit, return status zero
    INT 21h
MAIN ENDP


; SHARED SCREEN METHODS  /  all six features

;preparing screen, setting text mode BIOS, hiding cursor 

OpenScreen PROC
    MOV AX, 0003h 
    INT 10h
    MOV AH, 01h ;changes the text cursor shape
    MOV CH, 20h ; hides the cursor
    MOV CL, 7
    INT 10h
    MOV AX, 0  ; start mouse
    INT 33h    ; AX=FFFFh found, AX=0 not found
    CMP AX, 0
    JE OsReady 
    MOV mouseOK, 1 ; mouse is on
OsReady:
    RET
OpenScreen ENDP

; fills a rect with one color
; AL=0, blank the entire rectangle with colour BH.

ClearArea PROC
    PUSH BP   ;BIOS calls use BP internally
    MOV AX, 0600h
    INT 10h
    POP BP
    RET
ClearArea ENDP

; printing one text at a given row, column and colour.

PrintLine PROC
    PUSH BP
    PUSH BX
    PUSH CX
    MOV CH, 0
    MOV CL, [SI] ; CX = number of characters to display
    CMP CX, 0
    JE PlDone  ; nothing to print
    MOV BP, SI
    INC BP  ; ES:BP ,address of the first letter,, skip length
    MOV BH, 0  ; Use visible page zero
    MOV AX, 1300h ; ; AH = 13h print a string, AL=00h,one colour for the whole text
    INT 10h
PlDone:
    POP CX
    POP BX
    POP BP
    RET
PrintLine ENDP

; Print one digit
PrintDigit PROC
    PUSH SI
    ADD AL, '0' ; Convert number to its ASCII code (30h)
    MOV oneChar[1], AL ; 0 is holding the length
    LEA SI, oneChar
    CALL PrintLine
    POP SI
    RET
PrintDigit ENDP

; finding where a player's name is stored. seat in al, returns address in SI
NameAddress PROC
    MOV AH, 16; al = 16
    MUL AH  ; AX = seat * 16
    LEA SI, names ; start
    ADD SI, AX
    RET
NameAddress ENDP

;print a player's name when given the seat number.
PrintName PROC
    PUSH SI
    CALL NameAddress
    CALL PrintLine
    POP SI
    RET
PrintName ENDP

; prints a text in the middle of a row.calculates the column by itself.

CentreText PROC
    PUSH CX
    MOV AL, 80 ; Width of the screen
    SUB AL, [SI] ; minus the text length = empty cols
    MOV AH, 0
    MOV CL, 2
    DIV CL  ;half of the empty cols to the the left
    MOV DL, AL ; starting col
    POP CX
    CALL PrintLine
    RET
CentreText ENDP

;print a role name, given its number.

PrintRole PROC
    PUSH SI
    MOV AH, 8
    MUL AH; AX = role x 8, each label is 8 bytes
    LEA SI, roleWords
    ADD SI, AX; address of the label
    CMP DL, 80; 0 to 79
    JNE PrFixed; normal column, print there
    CALL CentreText; 80 means centre
    JMP PrDone
PrFixed:
    CALL PrintLine
PrDone:
    POP SI
    RET
PrintRole ENDP

;It gives every page a fresh start.
;It forgets the old buttons,
;clears the screen, and draws the top and bottom bars.
StartPage PROC
    MOV zoneCount, 0; forget the old buttons
    PaintBox 0, 0, 24, 79, 07h ; clear the whole screen to black
    PaintBox 0, 0, 0, 79, 1Fh; top bar, blue
    PaintBox 24, 0, 24, 79, 17h; bottom bar, blue
    InkText 0, 0, 1Bh, sBrand ; game name
    InkText 24, 0, 1Bh, sFooter; footer text
    CMP mouseOK, 0
    JE SpKeys; no mouse
    InkText 24, 48, 1Fh, sMouse
    JMP SpHeader
SpKeys:
    InkText 24, 48, 1Fh, sKeys
SpHeader:
    CMP roundNo, 0
    JNE SpRound ; the match has started
    InkText 0, 65, 1Bh, sIntro
    RET
SpRound:
    InkText 0, 66, 1Bh, sMatch
    DigitAt 0, 72, 1Fh, roundNo; print the real number over the 0
    RET
StartPage ENDP

;saves one clickable area: its key and its four edges.

AddZone PROC
    PUSH SI
    MOV SI, zoneCount; next free position
    MOV zoneKey[SI], AL
    MOV zoneTop[SI], CH;row
    MOV zoneLeft[SI], CL;col
    MOV zoneBottom[SI], DH;row
    MOV zoneRight[SI], DL;col
    INC zoneCount
    POP SI
    RET
AddZone ENDP

;prints the button text, calculates where the button ends
; aves it as a clickable area.
MakeButton PROC
    PUSH CX
    PUSH AX;PrintLine changes AX
    CALL PrintLine
    MOV CX, DX ; CH = row, CL = first column
    ADD DL, [SI];; first column + text length
    DEC DL ; Last column = first + length - 1
    POP AX  ; get the shortcut from AL
    CALL AddZone ; save the area
    POP CX
    RET
MakeButton ENDP

; Convert lowercase to uppercase.
; only to compare.
UpperKey PROC
    CMP AL, 'a'
    JL UkDone
    CMP AL, 'z'
    JG UkDone
    SUB AL, 32; small to capital
UkDone:
    RET
UpperKey ENDP

; checks which button was clicked.
; It returns that button's key in AL
;0 if the click was on no button.
FindClick PROC
    MOV SI, 0;first area
FcNext:
    CMP SI, zoneCount
    JGE FcMiss; no more areas
    MOV AL, clickY
    CMP AL, zoneTop[SI]
    JL FcSkip; click is above it
    CMP AL, zoneBottom[SI]
    JG FcSkip; click is below it
    MOV AL, clickX
    CMP AL, zoneLeft[SI]
    JL FcSkip; click is on its left
    CMP AL, zoneRight[SI]
    JG FcSkip ; click is on its right
    MOV AL, zoneKey[SI]; inside, return its key
    RET
FcSkip:
    INC SI
    JMP FcNext
FcMiss:
    MOV AL, 0; nothing was clicked
    RET
FindClick ENDP

;waits until the player presses a key
;or clicks the left mouse button
;returns the key in AL.
ReadEvent PROC;save registers and show the pointer
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    CMP mouseOK, 0
    JE RePoll; no mouse, skip
    MOV AX, 1; INT 33h, AX=1 shows the pointer
    INT 33h
RePoll:;check the keyboard
    MOV AH, 01h ; is a key waiting,only looks,doesn't wait
    INT 16h  ; ZF=1 means no key.
    JE ReMouse; no key, so check the mouse
    MOV AH, 00h; take the key
    INT 16h; AL = ASCII, AH = keyboard scan code
    JMP ReFinish
ReMouse:
    CMP mouseOK, 0
    JE RePoll; no mouse, check the keyboard again
    MOV AX, 3 ;reads buttons and position
    INT 33h  ; BX = button, CX = x, DX = y
    CMP BX, 1; 1 = left button
    JNE RePoll; not pressed, start again
    
    
    
    MOV BL, 8 ; One cell = 8 mouse units
    MOV AX, CX
    DIV BL                       
    MOV clickX, AL;col
    MOV AX, DX
    DIV BL
    MOV clickY, AL;row
ReRelease: ;wait for the button to be released
    MOV AX, 3
    INT 33h
    CMP BX, 0 ;0 = no button pressed
    JNE ReRelease
    CALL FindClick; AL = key of the clicked button
ReFinish:;hide the pointer and return
    CMP mouseOK, 0
    JE ReDone
    PUSH AX ; keep the answer
    MOV AX, 2;AX=2 hide the pointer
    INT 33h
    POP AX
ReDone:
    POP SI
    POP DX
    POP CX
    POP BX
    RET
ReadEvent ENDP

;waits until the player makes an allowed choice
;wrong key shows an error, and it waits again.
Choice PROC; h,r...
    PUSH SI
ChWait:
    CALL ReadEvent; get a key or click
    CALL UpperKey
    MOV SI, 0
ChTest:
    CMP SI, zoneCount
    JGE ChBad; checked all, not allowed
    CMP AL, zoneKey[SI]
    JE ChGood; allowed
    INC SI
    JMP ChTest
ChBad:
    InkText 23, 11, 0Ch, sInvalid; red message on row 23
    JMP ChWait
ChGood:
    POP SI
    RET; AL = chosen key
Choice ENDP

; ------------------- Circular table / Features 2, 3, 4, 5 -------------------

; Draw the navy tabletop between the five seat cards. Each strip has one
; row and equal margins. The narrow first and last strips round off the oval.
TableFelt PROC
    MOV SI, 0
TfStrip:
    MOV CX, SI
    MOV CH, CL
    ADD CH, 7                        ; Nine strips occupy rows 7 through 15
    MOV DH, CH                       ; Start and finish on the same row
    MOV CL, rimLeft[SI]
    MOV DL, 79
    SUB DL, CL                       ; Mirror the left margin about the centre
    MOV BH, 1Fh                      ; Navy remains the same throughout a round
    CALL ClearArea
    INC SI
    CMP SI, 9
    JL TfStrip
    RET
TableFelt ENDP

; Decide what the viewer may see for seat DI. Never use a secret role to
; colour an ordinary hidden seat. Only state 6 creates a selectable seat.
SeatStyle PROC
    MOV AX, DI
    CMP tableMode, 3
    JE SsPublic                      ; All roles are public at settlement
    CMP AL, babuSeat
    JE SsPublic
    CMP AL, policeSeat
    JE SsPublic
    MOV seatState, 5                 ; Babu sees three identical hidden cards
    CMP tableMode, 0
    JE SsDone
    MOV seatState, 6                 ; Police may select any of those three
    CMP tableMode, 1
    JE SsDone
    MOV seatState, 8                 ; Daroga cannot vote for their own seat
    CMP AL, darogaSeat
    JE SsDone
    MOV seatState, 7                 ; Or repeat the Police accusation
    CMP AL, policePick
    JE SsDone
    MOV seatState, 6
    RET
SsPublic:
    MOV AL, roles[DI]
    MOV seatState, AL
SsDone:
    RET
SeatStyle ENDP

; Draw the same 22-column name strip for every role. A teal strip with
; brackets means the player can select this seat. The text underneath also
; names the action, so players do not have to rely on the colour alone.
DrawSeat PROC
    CALL SeatStyle                   ; Decide what this player may see
    MOV cardTone, 1Fh                ; White on navy for non-interactive names
    MOV labelTone, 07h               ; Light grey on black for their labels
    CMP seatState, 6
    JNE DsPaint
    MOV cardTone, 30h                ; Black on teal for selectable names
    MOV labelTone, 0Bh               ; Bright cyan for the CHOOSE prompt
DsPaint:
    MOV CH, seatY[DI]
    MOV CL, seatX[DI]
    MOV DX, CX
    ADD DL, 21                       ; Paint the name strip across 22 columns
    MOV BH, cardTone
    CALL ClearArea
    MOV cardRow, CH
    MOV cardCol, CL
    INC cardCol                      ; Leave one blank cell before the number
    MOV AX, DI
    ADD AL, '1'                      ; Internal seat zero becomes visible seat 1
    CMP seatState, 6
    JNE DsFixed
    MOV seatBadge[2], AL
    ADD DH, 2                        ; Include the label and a row of padding
    CALL AddZone                     ; Reuse the coordinates used for drawing
    InkText cardRow, cardCol, cardTone, seatBadge
    JMP DsName
DsFixed:
    MOV seatNum[2], AL
    InkText cardRow, cardCol, cardTone, seatNum
DsName:
    ADD cardCol, 4                   ; Align each name and label vertically
    MOV AX, DI
    SeatName cardRow, cardCol, cardTone, AL
    INC cardRow
    RoleText cardRow, cardCol, labelTone, seatState
    RET
DrawSeat ENDP

; Draw all five seats and use the centre only for information about the
; current order. No caption or role changes a seat's position or its colour.
RoundTable PROC
    PUSH SI
    PUSH DI
    CALL TableFelt
    MOV DI, 0
RtSeat:
    CALL DrawSeat
    INC DI
    CMP DI, 5
    JL RtSeat
    CMP wantedRole, 5
    JNE RtOrder
    InkText 10, 35, 1Bh, sTable
    InkText 12, 32, 1Fh, sTableAsk
    JMP RtDone
RtOrder:
    CMP policePick, 5
    JNE RtAccused
    InkText 10, 37, 1Bh, sWanted
    RoleText 12, 80, 1Fh, wantedRole
    JMP RtDone
RtAccused:
    InkText 9, 37, 1Bh, sWanted
    RoleText 11, 80, 1Fh, wantedRole
    InkText 13, 33, 1Bh, sPick
    MOV AL, policePick
    INC AL
    DigitAt 13, 46, 1Fh, AL
RtDone:
    POP DI
    POP SI
    RET
RoundTable ENDP






; FEATURE 1 REGISTER FIVE PLAYERS, DRAW ROLES AND SHOW PRIVATE SLIPS


;everything of the landing page

RegistrationPage PROC;title and blue box
    NewPage sJoin;; "PLAYER REGISTRATION"
    InkText 2, 14, 0Eh, sLead; welcome line
    PaintBox 5, 4, 17, 34, 1Fh; blue box
    InkText 6, 8, 1Bh, sClockwise
    MOV DI, 0;list the five seats, seat counter
    MOV editRow, 8; first seat is on row 8
RgList:
    MOV AX, DI
    INC AL; seat 0 is shown as 1
    DigitAt editRow, 8, 1Eh, AL; seat number
    MOV AX, DI;after printing ax changes
    SeatName editRow, 12, 1Fh, AL; name
    ADD editRow, 2
    INC DI
    CMP DI, 5
    JL RgList
    
    
    
    InkText 6, 41, 0Bh, sPlayer; "PLAYER / SEAT"
    MOV AL, currentSeat
    INC AL
    DigitAt 6, 57, 0Eh, AL; whose turn
    InkText 8, 41, 07h, sHint; Enter a name
    InkText 12, 41, 07h, sEdit;Backspace
    KeyBox 15, 41, 3Fh, sSave, 13;Save button
    InkText 20, 10, 07h, sRuleA;two rules bottom
    InkText 21, 10, 07h, sRuleB
    RET
RegistrationPage ENDP

; Repaint just the editable field after a key
EditField PROC
    PaintBox 10, 41, 10, 70, 1Fh;clean the typing box
    MOV DX, 0A2Bh;Row 10,col 43
    MOV BL, 1Fh
    CALL PrintLine;print the name
    MOV AL, [SI]; name length
    ADD AL, 43;column just after the name
    MOV editCol, AL
    InkText 10, editCol, 1Eh, sCaret
    RET
EditField ENDP



;compares the new name with all earlier names
;returns AL = 1 if the name is taken, or 0 if it is new.
DuplicateName PROC
    LEA DI, names
DnNext:
    CMP DI, SI; Reached own slot without a match
    JE DnUnique;no match was found
    MOV CL, [SI]
    MOV CH, 0
    CMP CL, [DI]
    JNE DnSkip;differentlength,cannotbethesame
    MOV BX, 1;The first letter is at position one
DnChar:
    MOV AL, [BX+SI];letter of the new name
    CALL UpperKey
    MOV AH, AL
    MOV AL, [BX+DI];old name
    CALL UpperKey
    CMP AL, AH
    JNE DnSkip; different letter
    INC BX
    LOOP DnChar; cx times
    MOV AL, 1; All letters matched
    RET
DnSkip:
    ADD DI, 16;next name slot
    JMP DnNext
DnUnique:
    MOV AL, 0;not taken
    RET
DuplicateName ENDP

;It lets one player type a name
;checks every key, and saves the name
;only if it is valid.

ReadName PROC
    MOV AL, currentSeat
    CALL NameAddress
RnReset:
    MOV AL, 0
    MOV [SI], AL
RnDraw:
    CALL EditField
RnRead:
    CALL ReadEvent;key or click
    CMP AL, 13
    JE RnSave;EnterorSave
    CMP AL, 8
    JE RnErase;Backspace
    CMP AL, 32
    JL RnRead;controlkeysignore
    CMP AL, 126
    JG RnRead;notanormalcharacterignore
    MOV BH, 0;controlthespaces
    MOV BL, [SI];BX=current length
    CMP AL, ' '
    JNE RnAppend;not a space,add the leter
    CMP BL, 0
    JE RnRead; No space at the beginning
    MOV AH, [BX+SI];lastlettertyped
    CMP AH, ' '
    JE RnRead;no two spaces together
RnAppend:
    CMP BL, 15
    JL RnRoom;there is still room
    InkText 18, 41, 0Ch, sFull; "15 char..
    JMP RnRead
RnRoom:
    INC BL;new length
    MOV [BX+SI], AL;Storecharacter
    MOV [SI], BL;store the new length
    JMP RnChanged
RnErase:
    MOV AL, [SI]
    CMP AL, 0
    JE RnRead;nothing to erase
    DEC AL;Ignore the previous last character
    MOV [SI], AL;only make the length smaller
RnChanged:
    PaintBox 18, 41, 18, 78, 07h
    JMP RnDraw
RnSave:
    MOV BH, 0
    MOV BL, [SI]
    CMP BL, 0
    JNE RnTrim
    InkText 18, 41, 0Ch, sBlank;name cannot be empty
    JMP RnRead
RnTrim:
    MOV AL, [BX+SI]; last letter
    CMP AL, ' '
    JNE RnCheck
    DEC BL;remove a space at the end
    MOV [SI], BL
RnCheck:
    CALL DuplicateName
    CMP AL, 0
    JE RnDone;the nameisnew, accept
    InkText 18, 41, 0Ch, sTaken
    JMP RnReset
RnDone:
    RET
ReadName ENDP





RegisterPlayers PROC
    MOV currentSeat, 0
RpAgain:
    CALL RegistrationPage
    CALL ReadName; get one valid name
    INC currentSeat; next player
    CMP currentSeat, 5
    JL RpAgain
    RET
RegisterPlayers ENDP

;makes a random number from 0 to 119 and returns it in AX
;uses the computer's clock and a formula.

DealNumber PROC
    MOV AH, 00h;read the clock
    INT 1Ah;CX:DX
    ADD seed, DX ;low part of the time
    ADD seed, CX ; High part of the timr
DnRoll:;mix the number
    MOV AX, seed
    MOV BX, 25173
    MUL BX; DX:AX = previous seed x 25173
    ADD AX, 13849;Keep the low 16 bits for the next seed
    MOV seed, AX; save for next time
    MOV DX, 0
    MOV BX, 120
    DIV BX;AX = quotient, DX = remainder (0 to 119)
    CMP AX, 546;546 whole groups fit in 65,536(/120) values
    JE DnRoll;unfair number, try again
    MOV AX, DX;return the remainder
    RET
DealNumber ENDP


;puts one of each role in the array, mixes them with four swaps.
;and remembers where Babu, Daroga and Police are.


ShuffleRoles PROC
    MOV SI, 0
SrFill:;fill the array in order
    MOV AX, SI
    MOV roles[SI], AL;roles = 0, 1, 2, 3, 4
    INC SI
    CMP SI, 5
    JL SrFill
    CALL DealNumber; AX = 0 to 119
    MOV CX, 5; five cards not fixed yet
SrMix:
    MOV DX, 0
    DIV CX;DX=which card to pick, AX =kept for next time
    MOV SI, DX;SI = the picked position
    MOV DI, CX
    DEC DI;DI = the last position not fixed yet
    MOV BL, roles[SI]
    MOV BH, roles[DI]
    MOV roles[DI], BL;swap them
    MOV roles[SI], BH
    DEC CX;one more position is fixed
    CMP CX, 1
    JG SrMix;stop when only one card is left

    ; Locate the three special seats
    MOV SI, 0
SrLocate:
    MOV AX, SI;AL = seat number
    MOV BL, roles[SI];BL = role of that seat
    CMP BL, 0
    JNE SrOfficer
    MOV babuSeat, AL; role 0 is Babu
SrOfficer:
    CMP BL, 1
    JNE SrPolice
    MOV darogaSeat, AL; role 1 is Daroga
SrPolice:
    CMP BL, 2
    JNE SrNext
    MOV policeSeat, AL; role 2 is Police
SrNext:
    INC SI
    CMP SI, 5
    JL SrLocate
    RET
ShuffleRoles ENDP

;shows whose turn is next and waits until that player presses [R]
;does not show any role, so everyone can look at it.
PrivateHandoff PROC
    NewPage sPass;clean page,title "PRIVATE HANDOFF"
    MOV AL, currentSeat;finding in array
    INC AL;0to4,,1to5
    MOV shownSeat, AL; show to user
    PaintBox 6, 20, 14, 59, 1Fh; blue box
    InkText 7, 30, 1Bh, sPassTitle; "PASS THE
    InkText 11, 27, 1Bh, sPassSeat; "SEAT"
    DigitAt 11, 32, 1Bh, shownSeat;seat number
    SeatName 11, 36, 1Fh, currentSeat;player's name
    InkText 16, 24, 07h, sPassHint;"Everyone els
    KeyBox 20, 30, 30h, sReady, 'R'; "[R] I am 
    CALL Choice; wait for R
    RET
PrivateHandoff ENDP

; Use one private text slip for every player. The seat, player name,
; role and scoring reminder change, but the layout and colours stay fixed.
;press [H],clears the whole screen.
ShowSlip PROC
    NewPage sSlip;"YOUR SECR
    MOV BH, 0
    MOV BL, currentSeat;BX = seat index
    MOV AL, roles[BX];role of this seat
    MOV privateRole, AL;save role

    ;draw the header and the card
    PaintBox 5, 21, 5, 58, 70h;grey header
    InkText 5, 37, 70h, sOnly; "SEAT 0"
    DigitAt 5, 42, 70h, shownSeat; convert 0 to 1 and show
    PaintBox 6, 21, 14, 58, 1Fh; blue card
    MOV AL, currentSeat
    CALL NameAddress;SI = this player's name
    MOV DH, 7; row
    MOV BL, 1Fh; white on blue
    CALL CentreText; col calculate
    InkText 10, 35, 1Bh, sRoleTitle;"YOUR ROLE
    RoleText 12, 80, 1Fh, privateRole;role name, centred

    ;print the scoring reminder
    MOV AL, privateRole
    MOV AH, 64
    MUL AH; AX = role x 64
    LEA SI, slipHint;address of the first reminder
    ADD SI, AX;move to this role's reminder
    MOV DH, 17
    MOV BL, 0Fh
    CALL CentreText
    InkText 19, 12, 07h, sKeep; "Remember your role
    KeyBox 21, 30, 30h, sHide, 'H'; "[H] Hide my
    CALL Choice; wait for H
    PaintBox 0, 0, 24, 79, 07h;clear the whole screen
    RET
ShowSlip ENDP

;shuffles the roles once
;ets each player see their own slip.
DrawSlips PROC
    CALL ShuffleRoles;new rolesfor this round
    MOV currentSeat, 0
DrNext:
    CALL PrivateHandoff;"pass the..
    CALL ShowSlip;showplayer's role
    INC currentSeat
    CMP currentSeat, 5
    JL DrNext
    RET
DrawSlips ENDP

; ============================================================================
; FEATURE 2   /   BABU GIVES THE ORDER AND POLICE LOCKS AN ACCUSATION
; ============================================================================

; Show Babu and Police by name. Reset all public choices before drawing the
; table so last round's target and accusation cannot appear on this page.
BabuOrder PROC
    MOV wantedRole, 5
    MOV policePick, 5
    MOV clueId, 0
    MOV clueAnswer, 0
    MOV tableMode, 0                 ; Three concealed seats, no seat buttons
    NewPage sOrder
    InkText 2, 21, 0Fh, sOrderHelp
    CALL RoundTable
    KeyBox 21, 15, 30h, sChor, 'C'
    KeyBox 21, 43, 30h, sDakat, 'D'
    CALL Choice
    MOV wantedRole, 3                ; Dakat
    CMP AL, 'D'
    JE BoLocate
    MOV wantedRole, 4                ; Chor
BoLocate:
    MOV SI, 0
    MOV AL, wantedRole
BoSearch:
    CMP roles[SI], AL
    JE BoFound
    INC SI
    JMP BoSearch                     ; The shuffled deck contains each role
BoFound:
    MOV AX, SI
    MOV wantedSeat, AL               ; Save the exact target, never both roles
    RET
BabuOrder ENDP

; Convert a valid seat key to its permanent index and show the name before
; committing. Both Police and Daroga can go back without changing a score.
ConfirmPick PROC
    SUB AL, '1'                      ; A human key '1' refers to array slot 0
    MOV candidate, AL
    NewPage sConfirm
    PaintBox 6, 18, 15, 61, 1Fh
    CMP tableMode, 1
    JNE CpDaroga
    InkText 7, 29, 1Bh, sIsThis
    KeyBox 19, 19, 3Fh, sLock, 'L'
    JMP CpName
CpDaroga:
    InkText 7, 23, 1Bh, sNewPick
    KeyBox 19, 17, 3Fh, sSpend, 'L'
CpName:
    InkText 10, 26, 1Eh, sPassSeat
    MOV AL, candidate
    INC AL
    DigitAt 10, 31, 1Eh, AL
    SeatName 10, 35, 1Fh, candidate
    InkText 13, 26, 17h, sLooking
    RoleText 13, 40, 1Eh, wantedRole
    KeyBox 19, 45, 70h, sBack, 'B'
    CALL Choice                      ; Return 'L' for lock or 'B' for back
    RET
ConfirmPick ENDP

; Police may choose a hidden seat immediately or buy one clue first.
; SeatStyle only registers the three legal suspects in this mode. Going back
; from confirmation preserves the paid clue and never makes a second sale.
Investigate PROC
IvTable:
    MOV tableMode, 1
    NewPage sSearch
    InkText 2, 13, 0Fh, sSearchHelp
    CALL RoundTable
    CMP clueId, 0
    JNE IvPaid
    InkText 19, 16, 07h, sNoClue
    KeyBox 21, 22, 30h, sBuy, 'C'
    JMP IvChoose
IvPaid:
    ClueLine 20, clueId, clueAnswer
    InkText 22, 22, 07h, sPaid
IvChoose:
    CALL Choice
    CMP AL, 'C'
    JNE IvSeat
    CALL BuyClue
    JMP IvTable
IvSeat:
    CALL ConfirmPick
    CMP AL, 'B'
    JNE IvLock
    JMP IvTable
IvLock:
    MOV AL, candidate
    MOV policePick, AL               ; This is the one and only locked pick
    RET
Investigate ENDP

; ============================================================================
; FEATURE 3   /   OPTIONAL TRUTHFUL CLUE FOR 150 POINTS
; ============================================================================

; On a five-seat ring neighbours differ by 1 or by 4. For example the
; distance from internal seat 0 to 4 is 4, so human seats 1 and 5 touch.
; BL holds the reference seat. Leave the answer in clueAnswer.
NextToSeat PROC
    MOV AL, wantedSeat
    SUB AL, BL
    CMP AL, 0
    JGE NtDistance
    NEG AL                           ; Absolute distance in the fixed seating
NtDistance:
    MOV clueAnswer, 1
    CMP AL, 1
    JE NtDone
    CMP AL, 4
    JE NtDone
    MOV clueAnswer, 0
NtDone:
    RET
NextToSeat ENDP

; Only the three question buttons buy anything. Back is free. Store the
; chosen question as the receipt, then apply its fee once in Feature 5.
BuyClue PROC
    CMP clueId, 0
    JE BcMenu
    RET                              ; A second call cannot buy another clue
BcMenu:
    NewPage sCluePage
    InkText 3, 19, 0Fh, sClueIntro
    InkText 5, 15, 0Eh, sCluePrice
    KeyBox 8, 21, 1Fh, sAskA, '1'
    KeyBox 11, 21, 1Fh, sAskB, '2'
    KeyBox 14, 21, 1Fh, sAskC, '3'
    InkText 17, 8, 07h, sClueCost
    KeyBox 20, 26, 70h, sNoCharge, 'B'
    CALL Choice
    CMP AL, 'B'
    JE BcDone
    SUB AL, '0'
    MOV clueId, AL
    CMP AL, 3
    JE BcOdd
    MOV BL, babuSeat
    CMP AL, 1
    JE BcNear
    MOV BL, policeSeat
BcNear:
    CALL NextToSeat
    RET
BcOdd:
    MOV AL, wantedSeat
    INC AL                           ; Convert to the visible 1..5 number
    MOV AH, 0
    MOV BL, 2
    DIV BL                           ; Remainder 1 means odd, 0 means even
    MOV clueAnswer, AH
BcDone:
    RET
BuyClue ENDP

; Reusable clue receipt. AL is the question, AH the saved answer and DH the
; display row. Save both values because a video call temporarily uses AX.
PrintClue PROC
    PUSH BX
    MOV BX, AX
    CMP BL, 0
    JNE PcPaid
    InkText DH, 8, 07h, sDidNotBuy
    JMP PcEnd
PcPaid:
    InkText DH, 8, 0Bh, sClueUsed
    CMP BL, 1
    JNE PcOfficer
    InkText DH, 22, 0Fh, sNearA
    JMP PcAnswer
PcOfficer:
    CMP BL, 2
    JNE PcNumber
    InkText DH, 22, 0Fh, sNearB
    JMP PcAnswer
PcNumber:
    InkText DH, 22, 0Fh, sOdd
PcAnswer:
    CMP BH, 1
    JNE PcNo
    InkText DH, 58, 1Fh, sYes
    JMP PcEnd
PcNo:
    InkText DH, 58, 1Fh, sNo
PcEnd:
    POP BX
    RET
PrintClue ENDP

; ============================================================================
; FEATURE 4   /   THREE PRIVATE TURNS AND DAROGA'S ONE MATCH TOKEN
; ============================================================================

; A non-Daroga player gets only the neutral prompt. Daroga sees the same
; button if this permanent seat has already spent its token in an earlier deal.
PassOnly PROC
    NewPage sPrivate
    PaintBox 8, 13, 12, 66, 1Fh
    MOV AL, currentSeat
    CMP AL, darogaSeat
    JE PoSpent
    InkText 10, 29, 1Fh, sNeutral
    JMP PoButton
PoSpent:
    InkText 10, 16, 1Fh, sSpent
PoButton:
    KeyBox 17, 32, 3Fh, sPassKey, 'P'
    CALL Choice
    RET
PassOnly ENDP

; Only the real Daroga reaches this procedure. Table mode 2 blocks Babu,
; Police, Daroga and the Police pick. If Police picked Daroga, the two other
; hidden seats are both legal. No token is lost on Back or Pass.
OfferChallenge PROC
OcTable:
    MOV tableMode, 2
    NewPage sChallenge
    InkText 2, 12, 0Fh, sOffer
    CALL RoundTable
    InkText 19, 15, 07h, sRisk
    KeyBox 21, 25, 30h, sHold, 'P'
    CALL Choice
    CMP AL, 'P'
    JE OcDone
    CALL ConfirmPick
    CMP AL, 'L'
    JE OcSpend
    JMP OcTable
OcSpend:
    MOV AL, candidate
    MOV challenge, AL                ; Save the choice, but keep it private
    MOV BH, 0
    MOV BL, darogaSeat
    MOV tokenSpent[BX], 1            ; Index by seat, never by current role
OcDone:
    RET
OfferChallenge ENDP

; Always visit the three hidden seats in their original clockwise order.
; Do not announce whether a token was used until the public result.
PrivateTurns PROC
    MOV challenge, 5                 ; Only clear this round's pending guess
    MOV currentSeat, 0
PtLoop:
    MOV AL, currentSeat
    CMP AL, babuSeat
    JE PtNext
    CMP AL, policeSeat
    JE PtNext
    CALL PrivateHandoff              ; Ready is identical for all three seats
    MOV BH, 0
    MOV BL, currentSeat
    CMP BL, darogaSeat
    JNE PtNeutral
    CMP tokenSpent[BX], 0
    JNE PtNeutral
    CALL OfferChallenge
    JMP PtHide
PtNeutral:
    CALL PassOnly
PtHide:
    PaintBox 0, 0, 24, 79, 07h       ; Erase private text before the next turn
PtNext:
    INC currentSeat
    CMP currentSeat, 5
    JL PtLoop
    NewPage sGather                  ; Let all five gather before opening slips
    InkText 9, 24, 0Bh, sAllHere
    InkText 11, 22, 0Fh, sTogether
    KeyBox 16, 26, 3Fh, sOpen, 'V'
    CALL Choice
    RET
PrivateTurns ENDP

; ============================================================================
; FEATURE 5   /   POINT SETTLEMENT, PUBLIC REVEAL AND ROUND HISTORY
; ============================================================================

; Start with the five base points. SI walks byte roles, DI walks word gains.
; The Police result replaces only the two relevant base awards. Finally
; apply the clue fee and the independent challenge to the adjusted values.
SettlePoints PROC
    MOV SI, 0
    MOV DI, 0
StBase:
    MOV BL, roles[SI]
    MOV BH, 0
    ADD BX, BX                       ; Word offset for this role
    MOV AX, basePoints[BX]
    MOV gains[DI], AX
    INC SI
    ADD DI, 2
    CMP SI, 5
    JL StBase

    ; A hit against the other criminal is still a miss. Compare exact IDs.
    WordSlot SI, policeSeat
    WordSlot DI, wantedSeat
    MOV AL, policePick
    CMP AL, wantedSeat
    JNE StMiss
    MOV gains[DI], 0                 ; Police already has the base 800
    JMP StFee
StMiss:
    MOV gains[SI], 0
    MOV gains[DI], 800               ; Replace the base, never add 800 to it
StFee:
    CMP clueId, 0
    JE StChallenge
    SUB gains[SI], 150               ; A Police miss can therefore earn -150
StChallenge:
    MOV AL, challenge
    CMP AL, 5
    JE StTotals
    WordSlot BX, darogaSeat
    MOV AL, challenge
    CMP AL, wantedSeat
    JNE StPenalty
    ADD gains[BX], 300               ; Correct challenge gives 600 + 300
    JMP StTotals
StPenalty:
    SUB gains[BX], 200               ; Incorrect challenge gives 600 - 200
StTotals:
    MOV SI, 0
    MOV CX, 5
StAdd:
    MOV AX, gains[SI]
    ADD totals[SI], AX               ; Each gain enters the running total once
    ADD SI, 2
    LOOP StAdd
    RET
SettlePoints ENDP

; Push the round summary onto a dedicated array stack. This is separate
; from the small processor stack used by CALL, RET, PUSH and POP.
SaveRound PROC
    CMP historyTop, 160
    JL SvRoom
    RET                              ; Five entries already fill the array
SvRoom:
    LEA BX, historyStack
    ADD BX, historyTop               ; BX points to the next free record
    MOV SI, 0
SvRoles:
    MOV AL, roles[SI]
    MOV [BX+SI], AL
    INC SI
    CMP SI, 5
    JL SvRoles
    MOV AL, wantedRole
    MOV [BX+5], AL
    MOV AL, wantedSeat
    MOV [BX+6], AL
    MOV AL, policePick
    MOV [BX+7], AL
    MOV AL, clueId
    MOV [BX+8], AL
    MOV AL, clueAnswer
    MOV [BX+9], AL
    MOV AL, challenge
    MOV [BX+10], AL
    MOV AL, darogaSeat
    MOV [BX+11], AL

    ; Copy the scores as they were now. Later rounds change the live arrays.
    MOV SI, 0
    MOV CX, 5
SvScores:
    MOV AX, gains[SI]
    MOV [BX+SI+12], AX
    MOV AX, totals[SI]
    MOV [BX+SI+22], AX
    ADD SI, 2
    LOOP SvScores
    ADD historyTop, 32               ; Advance only after the record is complete
    RET
SaveRound ENDP

; Render any signed word in AX, right aligned at DH,DL. Work backwards in
; the buffer because division gives the last digit first. Zero also goes
; through the loop once, so it displays as 0 instead of an empty space.
PrintScore PROC
    PUSH CX
    PUSH SI
    PUSH DX
    MOV numLength, 0
    MOV numNegative, 0
    CMP AX, 0
    JGE PsMagnitude
    MOV numNegative, 1
    NEG AX                           ; DIV uses the unsigned magnitude
PsMagnitude:
    LEA SI, numBuffer
    ADD SI, 7                        ; Begin just beyond the final character
    MOV CX, 10
PsDigit:
    MOV DX, 0
    DIV CX                           ; AX = quotient, DX = remainder 0..9
    ADD DL, '0'
    DEC SI
    MOV [SI], DL
    INC numLength
    CMP AX, 0
    JNE PsDigit
    CMP numNegative, 0
    JE PsCount
    DEC SI
    MOV AL, '-'
    MOV [SI], AL
    INC numLength
PsCount:
    DEC SI
    MOV AL, numLength
    MOV [SI], AL                     ; Same counted format as every label
    POP DX                           ; Restore the desired rightmost column
    INC DL
    SUB DL, numLength                ; Calculate the first column of the text
    CALL PrintLine
    POP SI
    POP CX
    RET
PrintScore ENDP

; Turn the three hidden cards face up together. A completed round is
; already stored before anyone can open the scoreboard or the archive.
RevealTable PROC
    NewPage sReveal
    MOV tableMode, 3
    CALL RoundTable
    MOV AL, policePick
    CMP AL, wantedSeat
    JNE RvMiss
    InkText 2, 20, 0Bh, sHitLine
    JMP RvButton
RvMiss:
    InkText 2, 19, 0Fh, sMissLine
RvButton:
    KeyBox 21, 29, 30h, sToRecap, 'S'
    CALL Choice
    RET
RevealTable ENDP

; Set the browsing cursor DI to the newest entry without popping anything.
; The game calls this only after at least one complete record was saved.
NewestRecord PROC
    LEA DI, historyStack
    ADD DI, historyTop
    SUB DI, 32
    MOV AL, roundNo
    MOV viewRound, AL
    RET
NewestRecord ENDP

; Read one saved decision from DI. Even an old result uses the wanted
; player and accusation from THAT round. No active round state is modified.
RecordVerdict PROC
    DigitAt 0, 72, 1Fh, viewRound
    PaintBox 2, 4, 2, 75, 1Fh
    InkText 2, 8, 1Bh, sGoal
    RoleText 2, 16, 1Fh, [DI+5]
    InkText 2, 23, 1Eh, sHash
    MOV AL, [DI+6]
    INC AL
    DigitAt 2, 24, 1Eh, AL
    InkText 2, 33, 1Bh, sPickLabel
    MOV AL, [DI+7]
    INC AL
    DigitAt 2, 46, 1Eh, AL
    MOV AL, [DI+7]
    CMP AL, [DI+6]
    JNE VdMiss
    InkText 2, 59, 2Fh, sCorrect
    RET
VdMiss:
    InkText 2, 59, 4Fh, sWrong
    RET
RecordVerdict ENDP

; Print five rows from the record in DI. Each name still comes from the
; original seat list. BX first indexes bytes, then words for the two scores.
RecordScores PROC
    PaintBox 4, 4, 4, 75, 30h
    InkText 4, 7, 3Fh, sSeatCol
    InkText 4, 16, 3Fh, sNameCol
    InkText 4, 36, 3Fh, sRoleCol
    InkText 4, 51, 3Fh, sGainCol
    InkText 4, 65, 3Fh, sTotalCol
    MOV viewSeat, 0
    MOV viewRow, 6
RsPlayer:
    MOV AL, viewSeat
    INC AL
    DigitAt viewRow, 8, 0Eh, AL
    SeatName viewRow, 16, 0Fh, viewSeat
    MOV BL, viewSeat
    MOV BH, 0
    RoleText viewRow, 36, 0Bh, [BX+DI]
    ADD BX, BX
    MOV AX, [BX+DI+12]
    CMP AX, 0
    JL RsLoss
    ScoreAt viewRow, 55, 0Ah, [BX+DI+12]
    JMP RsTotal
RsLoss:
    ScoreAt viewRow, 55, 0Ch, [BX+DI+12]
RsTotal:
    ScoreAt viewRow, 69, 0Fh, [BX+DI+22]
    ADD viewRow, 2
    INC viewSeat
    CMP viewSeat, 5
    JGE RsDone
    JMP RsPlayer
RsDone:
    RET
RecordScores ENDP

; Show the saved clue and challenge after the score rows. A missing
; challenge is stored as seat 5 internally and is never printed as seat 6.
RecordExtras PROC
    ClueLine 16, [DI+8], [DI+9]
    InkText 18, 8, 0Eh, sChallengeR
    InkText 18, 15, 0Eh, sHash
    MOV AL, [DI+11]
    INC AL
    DigitAt 18, 16, 0Eh, AL
    MOV AL, [DI+10]
    CMP AL, 5
    JNE RxMade
    InkText 18, 22, 07h, sNotUsed
    RET
RxMade:
    InkText 18, 22, 0Fh, sChPick
    MOV AL, [DI+10]
    INC AL
    DigitAt 18, 39, 0Eh, AL
    MOV AL, [DI+10]
    CMP AL, [DI+6]
    JNE RxWrong
    InkText 18, 53, 2Fh, sWinCh
    RET
RxWrong:
    InkText 18, 53, 4Fh, sLoseCh
    RET
RecordExtras ENDP

; Both the settlement and the history screens reuse this same read-only view.
ShowRecord PROC
    CALL RecordVerdict
    CALL RecordScores
    CALL RecordExtras
    RET
ShowRecord ENDP

; Settle, save and reveal once per round. Reviewing a result later never
; calls SettlePoints again, so reopening the history cannot award more points.
RoundResult PROC
    CALL SettlePoints
    CALL SaveRound
    CALL RevealTable
    CALL NewestRecord
    NewPage sRecap
    CALL ShowRecord
    KeyBox 21, 29, 3Fh, sNextScores, 'T'
    CALL Choice
    RET
RoundResult ENDP

; Visit the newest entry first. Move only DI and viewRound on Older.
; Returning to the scoreboard leaves historyTop and all records untouched.
BrowseHistory PROC
    CALL NewestRecord
BhPage:
    NewPage sPast
    CALL ShowRecord
    KeyBox 21, 46, 70h, sBack, 'B'
    CMP viewRound, 1
    JE BhOldest
    KeyBox 21, 18, 3Fh, sOlder, 'O'
    JMP BhRead
BhOldest:
    InkText 21, 23, 08h, sFirst
BhRead:
    CALL Choice
    CMP AL, 'B'
    JE BhDone
    SUB DI, 32                       ; Previous array element in LIFO order
    DEC viewRound
    JMP BhPage
BhDone:
    RET
BrowseHistory ENDP

; ============================================================================
; FEATURE 6   /   FIVE ROUNDS, SIGNED STANDINGS, MOVEMENT AND WINNERS
; ============================================================================

; Copy the IDs and previous ranks. Bubble sort ONLY the ID copy. Use JGE,
; a signed comparison, so a score of -150 really does come below zero.
; Equal scores stay in seat order, which makes tied rows easy to follow.
SortSeats PROC
    MOV SI, 0
SoCopy:
    MOV AL, fixedIDs[SI]
    MOV rankOrder[SI], AL
    MOV AL, ranks[SI]
    MOV oldRanks[SI], AL
    INC SI
    CMP SI, 5
    JL SoCopy
    MOV CX, 4                        ; Four passes suffice for five seats
SoPass:
    MOV SI, 0
SoPair:
    WordSlot BX, rankOrder[SI]
    WordSlot DI, rankOrder[SI+1]
    MOV AX, totals[BX]
    CMP AX, totals[DI]
    JGE SoKeep                       ; Already in descending order
    MOV AL, rankOrder[SI]
    MOV AH, rankOrder[SI+1]
    MOV rankOrder[SI], AH
    MOV rankOrder[SI+1], AL
SoKeep:
    INC SI
    CMP SI, CX
    JL SoPair
    LOOP SoPass                      ; One fewer comparison on the next pass
    RET
SortSeats ENDP

; Assign competition ranks. Example: 900,900,600 gets ranks 1,1,3.
; Store rank and movement by permanent seat, not by the sorted row number.
; A move from rank 5 to rank 2 is a rise of 3 places.
RankPlayers PROC
    CALL SortSeats
    MOV bestRise, 0
    MOV placeNo, 1
    MOV SI, 0
RaNext:
    MOV BH, 0
    MOV BL, rankOrder[SI]            ; BX = seat, DI = score index
    MOV DI, BX
    ADD DI, DI
    MOV AX, totals[DI]
    CMP SI, 0
    JE RaStore
    CMP AX, lastPoints
    JE RaStore                       ; Keep the preceding rank on a tie
    MOV DX, SI
    INC DL
    MOV placeNo, DL                  ; Otherwise rank is sorted position + 1
RaStore:
    MOV lastPoints, AX
    MOV AL, placeNo
    MOV ranks[BX], AL
    MOV AH, oldRanks[BX]
    SUB AH, AL
    MOV movement[BX], AH
    CMP AH, bestRise                 ; Negative and zero changes cannot win
    JLE RaSkip
    MOV bestRise, AH
RaSkip:
    INC SI
    CMP SI, 5
    JL RaNext
    RET
RankPlayers ENDP

; Print the change for the seat in BX. Every player sharing the biggest
; positive move receives the same highlight, including on the final page.
ShowMovement PROC
    CMP roundNo, 1
    JE SmSame
    MOV AL, movement[BX]
    CMP AL, 0
    JNE SmChanged
SmSame:
    InkText viewRow, 47, 07h, sSame
    RET
SmChanged:
    JL SmDown
    InkText viewRow, 46, 0Ah, sUp
    DigitAt viewRow, 51, 0Ah, movement[BX]
    MOV AL, movement[BX]
    CMP AL, bestRise
    JNE SmDone
    InkText viewRow, 55, 2Fh, sTopRise
    RET
SmDown:
    InkText viewRow, 46, 0Ch, sDown
    MOV AL, movement[BX]
    NEG AL                           ; Direction is printed as DOWN
    DigitAt viewRow, 51, 0Ch, AL
SmDone:
    RET
ShowMovement ENDP

; Declare the result above the final table. If the second sorted player
; also has rank 1, every row marked WINNER shares the top score.
StandingsTitle PROC
    CMP roundNo, 5
    JE TiFinal
    NewPage sStand
    InkText 2, 19, 0Eh, sProgress
    RET
TiFinal:
    NewPage sFinal
    PaintBox 2, 4, 2, 75, 6Fh
    MOV BL, rankOrder[1]
    MOV BH, 0
    CMP ranks[BX], 1
    JE TiTied
    InkText 2, 25, 6Eh, sWinner
    SeatName 2, 34, 6Fh, rankOrder[0]
    RET
TiTied:
    InkText 2, 19, 6Fh, sSeveral
    RET
StandingsTitle ENDP

; Display one row per sorted ID. Use that ID to fetch the correct name,
; score and rank. The player and score arrays have never been moved.
StandingsRows PROC
    PaintBox 4, 4, 4, 75, 30h
    InkText 4, 6, 3Fh, sPlaceCol
    InkText 4, 13, 3Fh, sSeatCol
    InkText 4, 20, 3Fh, sNameCol
    InkText 4, 37, 3Fh, sTotalCol
    InkText 4, 46, 3Fh, sMoveCol
    MOV SI, 0
    MOV viewRow, 6
SbRow:
    MOV BH, 0
    MOV BL, rankOrder[SI]
    MOV viewSeat, BL
    DigitAt viewRow, 7, 0Eh, ranks[BX]
    MOV AL, viewSeat
    INC AL
    DigitAt viewRow, 14, 07h, AL
    SeatName viewRow, 20, 0Fh, viewSeat
    WordSlot DI, viewSeat
    ScoreAt viewRow, 41, 0Bh, totals[DI]
    CALL ShowMovement
    CMP roundNo, 5
    JNE SbNext
    CMP ranks[BX], 1
    JNE SbNext
    InkText viewRow, 67, 6Fh, sCrown
SbNext:
    ADD viewRow, 2
    INC SI
    CMP SI, 5
    JGE SbDone
    JMP SbRow
SbDone:
    RET
StandingsRows ENDP

; The first round establishes the baseline. Later pages explain the green
; highlight or report that no rank improved, as appropriate.
RankNote PROC
    CMP roundNo, 1
    JNE RkLater
    InkText 17, 10, 07h, sFirstRank
    JMP RkTie
RkLater:
    CMP bestRise, 0
    JNE RkUp
    InkText 17, 25, 07h, sNoRise
    JMP RkTie
RkUp:
    InkText 17, 11, 0Ah, sRiseNote
RkTie:
    InkText 18, 12, 07h, sTieNote
    RET
RankNote ENDP

; Let the players read the history any number of times. Returning from the
; archive only repaints the standings. Ranks and points are not recomputed.
ShowStandings PROC
SsPage:
    CALL StandingsTitle
    CALL StandingsRows
    CALL RankNote
    KeyBox 21, 18, 1Fh, sViewPast, 'H'
    CMP roundNo, 5
    JE SsFinal
    KeyBox 21, 42, 3Fh, sNextGame, 'N'
    JMP SsRead
SsFinal:
    KeyBox 21, 42, 3Fh, sFinish, 'F'
SsRead:
    CALL Choice
    CMP AL, 'H'
    JNE SsReturn
    CALL BrowseHistory
    JMP SsPage
SsReturn:
    RET
ShowStandings ENDP

; Match controller. The seat list and tokens live for the entire game.
; Every trip through this loop starts with a new shuffle. The fifth result
; stays visible until Finish, with the full history still available.
PlayMatch PROC
    MOV roundNo, 1
PmRound:
    CALL DrawSlips                   ; Feature 1. Private role draw
    CALL BabuOrder                   ; Feature 2. Select the wanted role
    CALL Investigate                 ; Features 2 and 3. Clue and accusation
    CALL PrivateTurns                ; Feature 4. Optional Daroga challenge
    CALL RoundResult                 ; Feature 5. Score, save and reveal
    CALL RankPlayers                 ; Feature 6. Sort and compare ranks once
    CALL ShowStandings               ; History or advance, then final winners
    CMP roundNo, 5
    JE PmEnd
    INC roundNo
    JMP PmRound
PmEnd:
    RET
PlayMatch ENDP

END MAIN
