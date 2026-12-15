(* =====================================================================
   FB_SortConveyor : 정/역 컨베이어 + B품 분류(푸셔) 라인 제어 기능 블록
   ---------------------------------------------------------------------
   - 표준 IEC 61131-3 ST만 사용 (제조사 확장 문법 없음)
   - 1회 호출 = 1스캔. 주기 태스크(10 ms)에서 매 스캔 호출한다.
   - 입출력 이름은 I/O 할당표(README)와 동일하다.
   - b접점 입력(PB_STOP, EMG_STOP, OL_OK)은 정상일 때 TRUE.

   스캔 처리 순서
     1) 에지 검출 (리셋 버튼, 입구/분기 센서)
     2) 감시 타이머 (직전 스캔의 상태·출력 기준)
     3) 알람 검출 및 래치
     4) 알람 리셋
     5) 상태 머신 (STOP / RUN_FWD / RUN_REV / ALARM) + 분류 서브시퀀스
     6) 출력 결정
   ===================================================================== *)
FUNCTION_BLOCK FB_SortConveyor
VAR_INPUT
    PB_START_FWD : BOOL;    (* 정회전 기동 버튼 (a접점) *)
    PB_START_REV : BOOL;    (* 역회전 기동 버튼 (a접점, 걸림 제거용) *)
    PB_STOP      : BOOL;    (* 정지 버튼 (b접점, 정상 TRUE) *)
    EMG_STOP     : BOOL;    (* 비상정지 (b접점, 정상 TRUE) *)
    OL_OK        : BOOL;    (* 열동계전기 95-96 (b접점, 정상 TRUE) *)
    PB_RESET     : BOOL;    (* 알람 리셋 버튼 (a접점) *)
    SEN_ENTRY    : BOOL;    (* 입구 제품 감지 *)
    SEN_TYPE_B   : BOOL;    (* B품 판별 (입구에서 함께 읽음) *)
    SEN_DIVERT   : BOOL;    (* 분기 위치 제품 감지 *)
    LS_PUSH_EXT  : BOOL;    (* 푸셔 전진 리밋 *)
    LS_PUSH_RET  : BOOL;    (* 푸셔 후진 리밋 *)
END_VAR
VAR_OUTPUT
    MC_FWD       : BOOL;    (* 정회전 전자접촉기 *)
    MC_REV       : BOOL;    (* 역회전 전자접촉기 *)
    SOL_PUSH     : BOOL;    (* 푸셔 솔레노이드 (단동: OFF = 후진) *)
    LAMP_RUN     : BOOL;    (* 운전 램프 *)
    LAMP_ALARM   : BOOL;    (* 알람 램프 *)
    BUZZER       : BOOL;    (* 부저 *)
    ALARM_CODE   : WORD;    (* bit0 비상정지, bit1 과부하, bit2 입구 걸림, bit3 푸셔 타임아웃 *)
    CNT_A        : UINT;    (* 양품(A) 수량 *)
    CNT_B        : UINT;    (* B품 배출 수량 *)
    STATE        : INT;     (* 0 STOP, 1 RUN_FWD, 2 RUN_REV, 9 ALARM *)
END_VAR
VAR CONSTANT
    (* 운전 상태 번호 *)
    ST_STOP      : INT := 0;
    ST_RUN_FWD   : INT := 1;
    ST_RUN_REV   : INT := 2;
    ST_ALARM     : INT := 9;
    (* 분류 서브시퀀스 단계 *)
    SORT_IDLE    : INT := 0;    (* 대기: 컨베이어 운전 *)
    SORT_PUSH    : INT := 1;    (* 컨베이어 정지, 푸셔 전진 *)
    SORT_RETURN  : INT := 2;    (* 푸셔 후진 대기 *)
    (* 시간 상수 *)
    T_RESTART    : TIME := T#500ms; (* 모터 정지 후 재기동 지연 (정역 전환 보호) *)
    T_JAM        : TIME := T#5s;    (* 입구 센서 연속 ON 허용 시간 *)
    T_PUSH       : TIME := T#2s;    (* 푸셔 전진/후진 리밋 도달 허용 시간 *)
    (* 알람 비트 *)
    ALM_EMG      : WORD := 16#0001; (* bit0 비상정지 *)
    ALM_OL       : WORD := 16#0002; (* bit1 과부하 트립 *)
    ALM_JAM      : WORD := 16#0004; (* bit2 입구 센서 걸림 *)
    ALM_PUSH     : WORD := 16#0008; (* bit3 푸셔 리밋 타임아웃 *)
END_VAR
VAR
    SortStep     : INT := 0;    (* 분류 서브시퀀스 단계 *)
    FlagB        : BOOL;        (* 입구~분기 구간 제품이 B품인지 기억 *)
    FlagA        : BOOL;        (* 분기 위치에 A품이 들어와 있음 (하강 에지에서 카운트) *)
    OldAlarm     : WORD;        (* 이번 스캔 검출 전 알람 코드 (새 알람 판별용) *)
    ResetEdge    : R_TRIG;      (* 리셋 버튼 상승 에지 *)
    EntryEdge    : R_TRIG;      (* 입구 센서 상승 에지 *)
    DivertRise   : R_TRIG;      (* 분기 센서 상승 에지 *)
    DivertFall   : F_TRIG;      (* 분기 센서 하강 에지 *)
    tmrRestart   : TON;         (* 모터 OFF 경과 시간 -> 재기동 허용 *)
    tmrJam       : TON;         (* 입구 센서 걸림 감시 *)
    tmrPushExt   : TON;         (* 푸셔 전진 리밋 감시 *)
    tmrPushRet   : TON;         (* 푸셔 후진 리밋 감시 *)
    StartOK      : BOOL;        (* 기동 조건 성립 *)
    CausesClear  : BOOL;        (* 모든 알람 원인 해소 *)
    NeedRelease  : BOOL;        (* 알람 후 기동 버튼 재입력 필요 *)
END_VAR

(* ---------- 1) 에지 검출: 상태와 무관하게 매 스캔 갱신 ---------- *)
ResetEdge(CLK := PB_RESET);
EntryEdge(CLK := SEN_ENTRY);
DivertRise(CLK := SEN_DIVERT);
DivertFall(CLK := SEN_DIVERT);

(* ---------- 2) 감시 타이머 (직전 스캔의 상태·출력 기준) ---------- *)
(* 정회전·역회전 접촉기가 모두 OFF인 시간. 전원 투입 직후에도 0.5 s 대기 *)
tmrRestart(IN := NOT MC_FWD AND NOT MC_REV, PT := T_RESTART);
(* 정회전 운전 중 입구 센서가 계속 ON = 제품 걸림 *)
tmrJam(IN := (STATE = ST_RUN_FWD) AND SEN_ENTRY, PT := T_JAM);
(* 솔레노이드 ON 후 전진 리밋 미도달 / OFF 후 후진 리밋 미도달 *)
tmrPushExt(IN := (SortStep = SORT_PUSH) AND NOT LS_PUSH_EXT, PT := T_PUSH);
tmrPushRet(IN := (SortStep = SORT_RETURN) AND NOT LS_PUSH_RET, PT := T_PUSH);

(* ---------- 3) 알람 검출 및 래치 (원인이 사라져도 비트 유지) ---------- *)
OldAlarm := ALARM_CODE;
IF NOT EMG_STOP THEN
    ALARM_CODE := ALARM_CODE OR ALM_EMG;
END_IF;
IF NOT OL_OK THEN
    ALARM_CODE := ALARM_CODE OR ALM_OL;
END_IF;
IF tmrJam.Q THEN
    ALARM_CODE := ALARM_CODE OR ALM_JAM;
END_IF;
IF tmrPushExt.Q OR tmrPushRet.Q THEN
    ALARM_CODE := ALARM_CODE OR ALM_PUSH;
END_IF;
(* 새 알람 비트가 생기면 부저 ON (확인 후 같은 원인이 계속돼도 다시 울리지 않음) *)
IF (ALARM_CODE AND NOT OldAlarm) <> 0 THEN
    BUZZER := TRUE;
END_IF;

(* ---------- 4) 알람 리셋 (리셋 버튼 상승 에지) ---------- *)
CausesClear := EMG_STOP AND OL_OK AND NOT SEN_ENTRY AND LS_PUSH_RET;
IF ResetEdge.Q THEN
    BUZZER := FALSE;                (* 원인이 남아 있어도 부저는 정지 = 알람 확인 *)
    IF CausesClear THEN
        ALARM_CODE := 16#0000;
        IF STATE = ST_ALARM THEN
            STATE := ST_STOP;       (* 자동 재기동 없음: 기동 버튼 필요 *)
        END_IF;
    END_IF;
END_IF;

(* ---------- 5) 상태 머신 ---------- *)
IF ALARM_CODE <> 0 THEN
    STATE := ST_ALARM;              (* 어느 상태든 알람이 최우선 *)
END_IF;

IF STATE = ST_STOP THEN
    (* 알람 리셋 후에는 기동 버튼이 한 번 떨어진 것을 확인해야 기동 허용
       (버튼을 누른 채 리셋해도 자동 재기동하지 않음) *)
    IF NOT PB_START_FWD AND NOT PB_START_REV THEN
        NeedRelease := FALSE;
    END_IF;
    StartOK := EMG_STOP AND OL_OK AND PB_STOP AND (ALARM_CODE = 0)
               AND tmrRestart.Q AND NOT NeedRelease;
    (* 정역 인터록: 같은 스캔에 둘 다 눌리면 어느 쪽도 기동 안 함 *)
    IF StartOK AND PB_START_FWD AND NOT PB_START_REV THEN
        STATE := ST_RUN_FWD;
        IF FlagB AND SEN_DIVERT THEN
            (* 분류 도중 정지했던 B품이 분기 위치에 그대로 있음:
               상승 에지가 다시 오지 않으므로 바로 분류 시퀀스 시작 *)
            SortStep := SORT_PUSH;
        ELSE
            SortStep := SORT_IDLE;
        END_IF;
    ELSIF StartOK AND PB_START_REV AND NOT PB_START_FWD THEN
        STATE := ST_RUN_REV;
        FlagB := FALSE;             (* 역회전 진입 시 B품 기억 해제 *)
        FlagA := FALSE;
    END_IF;

ELSIF STATE = ST_RUN_FWD THEN
    (* 운전 중 반대 방향 버튼(PB_START_REV)은 무시한다 *)
    IF NOT PB_STOP THEN
        STATE := ST_STOP;
    ELSE
        (* ----- 분류 서브시퀀스 ----- *)
        IF SortStep = SORT_IDLE THEN
            IF EntryEdge.Q THEN
                FlagB := SEN_TYPE_B;        (* 입구에서 품종 기억 *)
            END_IF;
            IF DivertRise.Q THEN
                IF FlagB THEN
                    SortStep := SORT_PUSH;  (* B품: 컨베이어 정지 후 푸셔 전진 *)
                ELSE
                    FlagA := TRUE;          (* A품: 통과 후 카운트 *)
                END_IF;
            ELSIF DivertFall.Q AND FlagA THEN
                IF CNT_A < 65535 THEN
                    CNT_A := CNT_A + 1;
                END_IF;
                FlagA := FALSE;
            END_IF;
        ELSIF SortStep = SORT_PUSH THEN
            IF LS_PUSH_EXT THEN
                IF CNT_B < 65535 THEN
                    CNT_B := CNT_B + 1;
                END_IF;
                SortStep := SORT_RETURN;    (* 솔레노이드 OFF -> 후진 *)
                FlagB := FALSE;             (* 배출·카운트 완료. 후진 중 정지 후 재기동해도 다시 밀지 않음 *)
            END_IF;
        ELSIF SortStep = SORT_RETURN THEN
            IF LS_PUSH_RET THEN
                SortStep := SORT_IDLE;      (* 후진 완료: 컨베이어 재가동 *)
            END_IF;
        END_IF;
    END_IF;

ELSIF STATE = ST_RUN_REV THEN
    (* 역회전: 분류·카운트·걸림 감시 없음. 정회전 버튼은 무시 *)
    IF NOT PB_STOP THEN
        STATE := ST_STOP;
    END_IF;
END_IF;

(* 정회전 운전이 아니면 분류 단계 초기화 (푸셔 후진, 컨베이어 정지 상태로).
   정지(STOP) 시 제품 기억(FlagA/FlagB)은 유지해 재기동 후에도 분류를 이어 간다
   (푸셔 전진 중 정지했다면 정회전 기동 시 바로 SORT_PUSH부터 다시 시작).
   알람 시에는 사람이 제품을 만졌을 수 있으므로 제품 기억도 지운다. *)
IF STATE <> ST_RUN_FWD THEN
    SortStep := SORT_IDLE;
END_IF;
IF STATE = ST_ALARM THEN
    FlagB := FALSE;
    FlagA := FALSE;
    NeedRelease := TRUE;            (* 리셋 후 기동 버튼을 다시 눌러야 기동 *)
END_IF;

(* ---------- 6) 출력 결정 ---------- *)
MC_FWD     := (STATE = ST_RUN_FWD) AND (SortStep = SORT_IDLE);
MC_REV     := (STATE = ST_RUN_REV) AND NOT MC_FWD;   (* 소프트웨어 상호 배타 *)
SOL_PUSH   := (STATE = ST_RUN_FWD) AND (SortStep = SORT_PUSH);
LAMP_RUN   := (STATE = ST_RUN_FWD) OR (STATE = ST_RUN_REV);
LAMP_ALARM := ALARM_CODE <> 0;
IF ALARM_CODE = 0 THEN
    BUZZER := FALSE;
END_IF;

END_FUNCTION_BLOCK
