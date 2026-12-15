# 소형 분류 컨베이어 PLC 제어 (IEC 61131-3 ST)

> **정/역 컨베이어 + B품 푸셔 분류 라인**을 표준 IEC 61131-3 ST로 제어한 프로그램입니다.
> 재사용 부품 FB(정역 모터·단동 실린더·알람 관리)를 조립한 구조이며, **자동/수동(조그·푸셔 단독) 운전 모드**와 정역 인터록, 비상정지·과부하·센서 이상(걸림, 실린더 리밋 타임아웃) 알람을 포함합니다.
> 실제 PLC 없이 **MATIEC(ST→C) + gcc**로 빌드해 부품 FB 단위 테스트와 시나리오 테스트를 자동 실행하며, 같은 스크립트가 GitHub Actions에서 돕니다.

[![ST tests](https://github.com/Seok-Hyun-Ann/plc-sorting-conveyor-st/actions/workflows/test.yml/badge.svg)](https://github.com/Seok-Hyun-Ann/plc-sorting-conveyor-st/actions/workflows/test.yml)

---

## 1. 설비 개요

```
        SEN_ENTRY                        SEN_DIVERT
        SEN_TYPE_B                           |
           |                                 v
  IN  ===>[o]===============================[o]==============>  OUT (A)
           ^      conveyor  M (MC_FWD / MC_REV)      ^
                                                     |
                                              +-------------+
                                              |  PUSHER     |  SOL_PUSH
                                              |  RET <-> EXT|  LS_PUSH_RET / LS_PUSH_EXT
                                              +-------------+
                                                     |
                                                     v
                                                 OUT (B)

  Panel : PB_START_FWD  PB_START_REV  PB_STOP(b)  PB_RESET  EMG_STOP(b)
          SS_AUTO(자동/수동)  PB_JOG_FWD  PB_JOG_REV  PB_PUSH_MAN
  Lamp  : LAMP_RUN  LAMP_AUTO  LAMP_ALARM  BUZZER   Motor protect : OL_OK (95-96, b)
```

- 제품이 입구를 지날 때 판별 센서로 A/B를 기억하고, 분기 위치에서 B품이면 컨베이어를 세운 뒤 푸셔로 밀어냅니다.
- 역회전은 걸린 제품을 빼기 위한 조작용이며, 역회전 중에는 분류·카운트를 하지 않습니다.
- 수동 모드에서는 조그(누르는 동안만 정/역 운전)와 푸셔 단독 전진으로 점검·걸림 제거를 합니다.

### 1.1 프로그램 구조 (FB 구조도)

```mermaid
flowchart TB
    IN["입력 %IX 15점<br/>버튼·SS_AUTO·센서·리밋"] --> MAIN["PRG_Main<br/>I/O 주소 매핑만"]
    MAIN --> OUT["출력 %QX / %QW<br/>MC_FWD·MC_REV·SOL_PUSH·램프·BUZZER·ALARM_CODE"]
    subgraph LINE["Line : FB_SortConveyor"]
        CORE["라인 고유 로직<br/>운전 모드·상태 머신·제품 추적·분류·입구 걸림 감시"]
        MOTOR["Motor : FB_MotorRevFwd<br/>정역 모터"]
        PUSHER["Pusher : FB_Cylinder<br/>단동 실린더"]
        ALARM["Alarm : FB_AlarmMgr<br/>알람 관리"]
        CORE -- "CMD_FWD, CMD_REV, PERMIT, T_RESTART" --> MOTOR
        MOTOR -- "MC_FWD, MC_REV, READY" --> CORE
        CORE -- "CMD, LS_EXT, LS_RET, MON_EN, T_MOVE" --> PUSHER
        PUSHER -- "SOL, FAULT" --> CORE
        CORE -- "TRIG(WORD), CLEAR_OK, RESET" --> ALARM
        ALARM -- "CODE, ACTIVE, BUZZER, RESET_DONE" --> CORE
    end
    MAIN -- "입력 15개" --> CORE
    CORE -- "출력 11개" --> MAIN
```

`PRG_Main`은 주소만 연결하고, 제어 로직은 모두 `FB_SortConveyor` 안에 있습니다. 출력 11개에는 I/O 주소가 없는 모니터링 값 `CNT_A`, `CNT_B`, `STATE`가 포함됩니다. `Pusher.FAULT`는 알람 bit3, `Motor.READY`는 기동 조건(0.5 s 재기동 지연)으로 쓰입니다.

| FB | 맡는 일 (설비와 무관한 부품은 다른 라인에 그대로 재사용) |
|---|---|
| `FB_MotorRevFwd` | 정/역 동시 요청 무시, 출력 상호 배타, 역전 시 정지 후 `T_RESTART`(0.5 s) 지연, `PERMIT` = FALSE면 즉시 정지. `READY` = 두 출력 OFF가 `T_RESTART` 이상 지속 |
| `FB_Cylinder` | `SOL` = `CMD`. 명령이 바뀐 뒤 `T_MOVE`(2 s) 안에 해당 리밋 미도달이면 `FAULT`(비래치). `MON_EN` = FALSE면 감시 취소 |
| `FB_AlarmMgr` | 알람 비트 래치, 새 비트 발생 시 부저, 리셋 버튼 상승 에지 + 원인 해소 시 해제(아니면 부저만 OFF) |
| `FB_SortConveyor` | 위 부품을 조립. 기동 조건·모드 전환·분류 시퀀스를 판단해 부품에 명령을 주고, 알람 원인 비트를 모아 `FB_AlarmMgr`에 넘김 |

## 2. I/O 할당표

| 신호 | 방향 | 주소 | 접점 | 설명 |
|---|---|---|---|---|
| PB_START_FWD | IN BOOL | %IX0.0 | a | 정회전 기동 |
| PB_START_REV | IN BOOL | %IX0.1 | a | 역회전 기동(걸림 제거용) |
| PB_STOP | IN BOOL | %IX0.2 | b (정상 TRUE) | 정지 |
| EMG_STOP | IN BOOL | %IX0.3 | b (정상 TRUE) | 비상정지 |
| OL_OK | IN BOOL | %IX0.4 | b (정상 TRUE) | 열동계전기 95-96 |
| PB_RESET | IN BOOL | %IX0.5 | a | 알람 리셋 |
| SEN_ENTRY | IN BOOL | %IX0.6 | a | 입구 제품 감지 |
| SEN_TYPE_B | IN BOOL | %IX0.7 | a | B품 판별(입구에서 함께 읽음) |
| SEN_DIVERT | IN BOOL | %IX1.0 | a | 분기 위치 제품 감지 |
| LS_PUSH_EXT | IN BOOL | %IX1.1 | a | 푸셔 전진 리밋 |
| LS_PUSH_RET | IN BOOL | %IX1.2 | a | 푸셔 후진 리밋 |
| SS_AUTO | IN BOOL | %IX1.3 | a (TRUE=자동) | 자동/수동 선택 스위치. 단선 시 수동(안전 측) |
| PB_JOG_FWD | IN BOOL | %IX1.4 | a | 수동 정회전 조그 |
| PB_JOG_REV | IN BOOL | %IX1.5 | a | 수동 역회전 조그 |
| PB_PUSH_MAN | IN BOOL | %IX1.6 | a | 수동 푸셔 전진 |
| MC_FWD | OUT BOOL | %QX0.0 | | 정회전 전자접촉기 |
| MC_REV | OUT BOOL | %QX0.1 | | 역회전 전자접촉기 |
| SOL_PUSH | OUT BOOL | %QX0.2 | | 푸셔 솔레노이드(단동, OFF=후진) |
| LAMP_RUN | OUT BOOL | %QX0.3 | | 운전 램프 |
| LAMP_ALARM | OUT BOOL | %QX0.4 | | 알람 램프 |
| BUZZER | OUT BOOL | %QX0.5 | | 부저 |
| LAMP_AUTO | OUT BOOL | %QX0.6 | | 자동 모드 표시 (= SS_AUTO) |
| ALARM_CODE | OUT WORD | %QW1 | | bit0 비상정지, bit1 과부하, bit2 입구 걸림, bit3 푸셔 타임아웃 |
| CNT_A, CNT_B | OUT UINT | (내부) | | 양품 / B품 수량 |
| STATE | OUT INT | (내부) | | 0 STOP, 1 RUN_FWD, 2 RUN_REV, 3 MANUAL, 9 ALARM |

비상정지·정지·과부하는 **b접점(정상 시 TRUE)** 으로 받아, 단선 시에도 안전 측(정지)으로 동작합니다.

## 3. 시퀀스

### 3.1 운전 상태 전이

```mermaid
stateDiagram-v2
    state "0 STOP" as STOP
    state "1 RUN_FWD" as RUN_FWD
    state "2 RUN_REV" as RUN_REV
    state "3 MANUAL" as MANUAL
    state "9 ALARM" as ALARM

    [*] --> STOP
    STOP --> RUN_FWD : PB_START_FWD 단독 + 기동 조건
    RUN_FWD --> STOP : PB_STOP OFF
    STOP --> RUN_REV : PB_START_REV 단독 + 기동 조건
    RUN_REV --> STOP : PB_STOP OFF
    STOP --> MANUAL : SS_AUTO OFF
    RUN_FWD --> MANUAL : SS_AUTO OFF (즉시 정지)
    RUN_REV --> MANUAL : SS_AUTO OFF (즉시 정지)
    MANUAL --> STOP : SS_AUTO ON
    STOP --> ALARM : 알람 비트 발생
    RUN_FWD --> ALARM : 알람 비트 발생
    RUN_REV --> ALARM : 알람 비트 발생
    MANUAL --> ALARM : 알람 비트 발생
    ALARM --> STOP : PB_RESET↑ + 원인 해소 + SS_AUTO ON
    ALARM --> MANUAL : PB_RESET↑ + 원인 해소 + SS_AUTO OFF
```

알람은 어느 상태에서든 최우선이며, 알람 중에는 모드 스위치를 바꿔도 9 ALARM을 유지합니다. 전원 투입 시 SS_AUTO가 OFF면 첫 스캔에 바로 3 MANUAL이 됩니다.

| 현재 상태 | 조건 | 다음 상태 | 출력 |
|---|---|---|---|
| 0 STOP | 기동 조건 성립 + PB_START_FWD만 ON | 1 RUN_FWD | MC_FWD, LAMP_RUN |
| 0 STOP | 기동 조건 성립 + PB_START_REV만 ON | 2 RUN_REV | MC_REV, LAMP_RUN |
| 0 STOP | 정·역 버튼 동시 ON | 0 STOP (무시) | — |
| 1 RUN_FWD / 2 RUN_REV | PB_STOP = FALSE | 0 STOP | 모든 모터·솔레노이드 OFF |
| 1 RUN_FWD / 2 RUN_REV | 반대 방향 기동 버튼 | 유지 (무시) | — |
| 어느 상태든 | 알람 비트 발생 | 9 ALARM | 모터·SOL·LAMP_RUN OFF, LAMP_ALARM·BUZZER ON |
| 9 ALARM | PB_RESET 상승 에지 + 모든 원인 해소 | 0 STOP (SS_AUTO OFF면 3 MANUAL) | 알람 램프·부저 OFF (자동 재기동 없음) |
| 0 / 1 / 2 | SS_AUTO = FALSE | 3 MANUAL | 모터·SOL 즉시 OFF, 분류 단계·B플래그 해제 (알람 아님) |
| 3 MANUAL | SS_AUTO = TRUE | 0 STOP | 첫 자동 기동에 원점 조건 추가 (3.3) |

**기동 조건**: 자동 모드의 STOP 상태, EMG_STOP·OL_OK·PB_STOP 정상, 알람 없음, **모터(MC_FWD·MC_REV) OFF 후 0.5 s 경과**(전원 투입 직후 포함). 수동에서 자동으로 바꾼 뒤 첫 기동만 푸셔 후진 위치와 기동 버튼 재입력이 추가로 필요합니다.
기동 버튼은 레벨 입력으로 처리하고, 상태 변수가 자기유지 역할을 합니다.

### 3.2 분류 서브시퀀스 (RUN_FWD에서만)

```mermaid
stateDiagram-v2
    state "SORT_IDLE 컨베이어 운전 (MC_FWD ON)" as IDLE
    state "SORT_PUSH 컨베이어 정지, SOL_PUSH ON" as PUSH
    state "SORT_RETURN SOL_PUSH OFF (후진)" as RETURN

    [*] --> IDLE : 정회전 기동
    [*] --> PUSH : 정회전 기동 시 B플래그 ON + SEN_DIVERT ON
    IDLE --> PUSH : SEN_DIVERT↑ + B플래그 ON
    PUSH --> RETURN : LS_PUSH_EXT ON → CNT_B + 1, B플래그 해제
    RETURN --> IDLE : LS_PUSH_RET ON → MC_FWD 재가동

    note right of IDLE
        SEN_ENTRY↑ 에서 B플래그 = SEN_TYPE_B
        A품은 SEN_DIVERT↓ 에서 CNT_A + 1
    end note
```

RUN_FWD를 벗어나면(정지·역회전·알람·수동) 단계는 SORT_IDLE로 돌아가고 SOL_PUSH가 꺼져 푸셔가 후진합니다.

| 단계 | 동작 | 다음 단계로 가는 조건 |
|---|---|---|
| SORT_IDLE | 컨베이어 운전(MC_FWD ON). SEN_ENTRY ↑ 에서 SEN_TYPE_B 값을 B플래그로 기억 | SEN_DIVERT ↑ 이고 B플래그 = TRUE |
| SORT_PUSH | 컨베이어 정지(상태는 RUN_FWD, LAMP_RUN 유지), SOL_PUSH ON | LS_PUSH_EXT ON → **CNT_B + 1**, B플래그 해제 |
| SORT_RETURN | SOL_PUSH OFF(후진) | LS_PUSH_RET ON → SORT_IDLE(MC_FWD 재가동) |

- A품(B플래그 = FALSE): 분기 센서를 지나 **SEN_DIVERT ↓ 에서 CNT_A + 1**.
- 정지 시에는 분류 단계만 초기화(SOL_PUSH OFF → 푸셔 후진, 알람 아님)하고 제품 기억(B플래그)은 유지해 재기동 후 분류를 이어 갑니다.
- **분류 도중 정지 후 재기동**: 정회전 기동 시 B플래그 = TRUE이고 SEN_DIVERT = TRUE(B품이 분기 위치에 그대로 있음)이면 상승 에지를 기다리지 않고 바로 SORT_PUSH부터 다시 시작해 B품을 놓치지 않습니다.
- B플래그는 전진 리밋 도달(CNT_B + 1) 시점에 해제합니다. 후진 중 정지 후 재기동해도 같은 제품을 다시 밀거나 두 번 세지 않습니다.
- 역회전 진입·알람·수동 전환 시에는 제품 기억(B플래그)까지 지웁니다(제품 위치를 믿을 수 없으므로).

### 3.3 운전 모드 (자동 / 수동)

| 항목 | 자동 (SS_AUTO = TRUE) | 수동 (SS_AUTO = FALSE, STATE 3) |
|---|---|---|
| 조작 | PB_START_FWD / REV (자기유지) | PB_JOG_FWD / REV, PB_PUSH_MAN (누르는 동안만) |
| 무시되는 입력 | 조그·수동 푸셔 | 기동 버튼 |
| 분류·카운트·입구 걸림 감시 | 정회전 중 동작 | 안 함 (CNT 불변) |
| 푸셔 타임아웃 감시 (bit3) | 정회전 운전 중 | 항상 |
| LAMP_RUN / LAMP_AUTO | 운전 중 ON / ON | OFF (조그 중에도) / OFF |

| 전환·조작 | 조건과 동작 |
|---|---|
| 자동 → 수동 | 운전 중이어도 즉시 모터·SOL OFF, 분류 단계·B플래그 해제, 알람 아님. 푸셔 동작 중이었다면 후진 리밋까지 2 s 감시가 이어짐 |
| 수동 → 자동 | STATE 0. **전환 뒤 첫 자동 기동만** 푸셔 후진 위치(LS_PUSH_RET)와 기동 버튼을 한 번 뗀 뒤 다시 누르기를 추가로 요구 (전원 투입 첫 스캔은 전환으로 보지 않음) |
| 조그 | EMG_STOP·OL_OK·PB_STOP 정상, 알람 없음, 모터 OFF 후 0.5 s 경과, 푸셔가 후진 위치이고 SOL OFF. 정/역 조그 동시 입력이면 둘 다 OFF |
| 수동 푸셔 | 안전 입력 정상이고 모터(MC_FWD·MC_REV)가 모두 OFF일 때만. 푸셔 동작 중 조그는 무시 |
| 조그·푸셔 동시 | 둘 다 멈춘 상태에서 함께 눌리면 둘 다 동작 안 함. 한쪽이 이미 동작 중이면 그쪽만 계속 |
| 버튼을 누른 채 진입 | 수동 진입·알람 리셋·전원 투입 때 이미 눌려 있던 조그·푸셔 버튼은 한 번 떼야 동작 |
| 알람 중 모드 변경 | STATE 9 유지. 리셋 성공 시 그때의 SS_AUTO로 STATE 0 / 3 결정 |

## 4. 인터록·안전 조건

### 4.1 인터록

| 항목 | 구현 |
|---|---|
| 정역 상호 배타 | `FB_MotorRevFwd`가 어떤 스캔에도 MC_FWD·MC_REV를 함께 내지 않음 (단위 테스트와 모든 시나리오가 매 스캔 확인) |
| 정역 동시 입력 | 같은 스캔에 PB_START_FWD·PB_START_REV 둘 다 ON이면 어느 쪽도 기동 안 함 |
| 운전 중 반대 방향 입력 | 무시. 방향 전환은 정지 → 0.5 s 경과 → 반대 방향 기동 |
| 재기동 지연 | 모터 OFF 후 0.5 s 동안 기동·조그 시작 금지 (역전 제동 전류·기계 충격 방지). 자동 분류 중 일시정지 후 같은 방향 재가동은 지연 없음 |
| 조그·푸셔 상호 배타 | 조그는 푸셔 후진 위치·SOL OFF에서만, 수동 푸셔는 모터 OFF에서만 |
| 하드웨어 인터록(권장) | 실제 배선에서는 MC_FWD/MC_REV 상호 b접점 인터록을 함께 구성 |

### 4.2 알람 (발생 즉시 STATE = 9, 모터·SOL·LAMP_RUN OFF, LAMP_ALARM·BUZZER ON, 비트 래치)

| bit | 알람 | 발생 조건 | 리셋 가능 조건 |
|---|---|---|---|
| 0 | 비상정지 | EMG_STOP = FALSE (어느 상태든, 최우선) | EMG_STOP 해제(TRUE) |
| 1 | 과부하 트립 | OL_OK = FALSE (어느 상태든) | 열동계전기 복귀(TRUE) |
| 2 | 입구 센서 걸림 | RUN_FWD 중 SEN_ENTRY가 5 s 넘게 연속 ON | SEN_ENTRY = FALSE (제품 제거) |
| 3 | 푸셔 타임아웃 | SOL_PUSH ON 후 2 s 안에 LS_PUSH_EXT 미도달, 또는 OFF 후 2 s 안에 LS_PUSH_RET 미도달 (리밋 고장·실린더 고착). 자동 정회전 운전 중과 수동 모드에서 감시 | LS_PUSH_RET = TRUE (후진 위치 복귀) |

**리셋 규칙**: PB_RESET 상승 에지에서
- 모든 원인 해소(EMG_STOP, OL_OK, SEN_ENTRY = FALSE, LS_PUSH_RET) → ALARM_CODE = 0, 램프·부저 OFF, STATE = 0 STOP (수동 선택 중이면 3 MANUAL)
- 원인이 남아 있으면 **부저만 OFF**(알람 확인), 알람 코드·램프·상태 유지
- 리셋 후에도 **자동 재기동 없음** — 기동 버튼을 다시 눌러야 하며(누른 채 리셋했다면 한 번 떼고 다시 눌러야 함) 0.5 s 지연 조건도 적용

## 5. 설계 가정

- 입구~분기 구간에는 제품이 **최대 1개**만 있다고 가정합니다(상류에서 간격 보장). 여러 개를 추적하려면 FIFO(시프트 레지스터)로 확장합니다.
- 판별 센서(SEN_TYPE_B)는 입구 센서 상승 에지 시점에 값이 확정되어 있다고 봅니다.
- 푸셔는 단동 실린더(솔레노이드 OFF 시 스프링 후진)입니다. 그래서 알람 시 SOL_PUSH OFF가 안전 위치입니다.
- 스캔 주기 10 ms. 감시 타이머는 직전 스캔 상태를 기준으로 돌기 때문에 실제 동작은 공칭 시간보다 최대 1스캔 늦을 수 있습니다.
- 소프트웨어 비상정지는 표시·시퀀스용입니다. 실제 설비에서는 비상정지 회로를 PLC와 별도로 하드와이어(안전 릴레이)로 구성해야 합니다.

## 6. 테스트

### 6.1 구조

```
 src/*.st (Config 제외)  +  test/lib/*.st  +  시나리오 1개(test_*.st 또는 unit_*.st)  +  자동 생성 CONFIGURATION(10 ms TASK)
                                   │  iec2c (MATIEC: ST -> C)
                                   v
                     C 코드 + test/harness/main.c  --gcc-->  시나리오별 실행 파일 1개
```

- `test/unit_*.st`: 부품 FB 단위 테스트. 부품 FB를 상위 FB 없이 단독 인스턴스로 호출합니다.
- `test/test_*.st`: 라인 시나리오. `FB_SortConveyor`를 `dut` 인스턴스로 매 스캔 호출하며, 시각별로 입력을 넣고 기대값을 확인합니다. test_01~07은 자동 모드(SS_AUTO = TRUE) 운전, test_08~12는 운전 모드 시나리오입니다.
- `test/lib/`: `FB_Assert`(판정: 확인 수·실패 수 집계), `FB_CylinderSim`(푸셔 실린더 설비 모델: SOL에 따라 리밋 입력을 만들고 고착·리밋 고장을 주입).
- `test/harness/main.c`: 제어 로직 없음. 10 ms 가상 시간으로 스캔 루프를 돌리고, 판정 변수(`%MW100` 실패 수, `%MD100` 확인 수, `%MX100.0` 완료)만 읽어 PASS/FAIL과 종료 코드를 정합니다.
- 첫 단계 `src_compile`: `src/` 전체(Config 포함)를 단독으로 빌드해 1000스캔 실행합니다.
- 모든 시나리오에서 **매 스캔 MC_FWD·MC_REV 동시 ON 없음**을 확인합니다. 시간 기대값은 경계 ±1스캔을 피해 창으로 확인합니다(예: 0.5 s → 0.4 s엔 OFF, 0.6 s엔 ON).

| 단위 테스트 | 확인 내용 |
|---|---|
| unit_01 정역 모터 | 전원 투입 후 READY 시각, PERMIT OFF 즉시 정지, 정·역 동시 요청 OFF, 같은 방향 재요청 즉시 ON, 역전 시 즉시 OFF 후 0.5 s 뒤 반대 ON(출력이 이미 꺼져 있어도), T_RESTART 변경, 매 스캔 상호 배타 |
| unit_02 실린더 | SOL = CMD, 정상 전진·후진, 전진 리밋 미도달·후진 리밋 미도달 FAULT(명령 변화 시점 기준, 1.9 s 도달은 정상), FAULT 비래치, MON_EN OFF 시 감시 없음, T_MOVE 변경 |
| unit_03 알람 관리 | 비트 래치·ACTIVE, 새 비트에만 부저, 리셋 상승 에지 + 원인 해소 시 해제·RESET_DONE 1스캔, 원인 남으면 부저만 OFF, 리셋 버튼 유지로는 동작 없음 |

| 시나리오 | 확인 내용 |
|---|---|
| test_01 정상 운전 | 전원 투입 후 0.5 s 기동 금지, 자기유지, A품 통과·CNT_A, B품 정지→푸셔→복귀→재가동·CNT_B, 정지 후 자동 재기동 없음, 정지 버튼 누른 채 기동 무시 |
| test_02 비상정지 | 즉시 전체 OFF·알람 래치, 비상정지 중 리셋은 부저만 OFF, 해제 후 리셋, 자동 재기동 없음, 기동 버튼 누른 채 리셋 → 기동 안 됨, 푸셔 전진 중 비상정지 → SOL 즉시 OFF |
| test_03 과부하 | 정회전 중 트립·래치·리셋(상승 에지에서만), 기동 버튼 누른 채 리셋 → 기동 안 됨, 역회전 중 트립 |
| test_04 입구 걸림 | 4.8 s 정상 / 5.2 s 알람 bit2, 센서 ON 중 리셋 불가, 역회전 중에는 걸림 감시 없음 |
| test_05 푸셔 타임아웃 | 실린더 고착(전진 리밋 미도달), 후진 리밋 고장 각각 1.8 s 정상 / 2.2 s 알람 bit3, 리밋 복구 전 리셋 불가 |
| test_06 정역 인터록 | 동시 입력 무시, 운전 중 반대 입력 무시, 정지 후 0.5 s 재기동 지연 |
| test_07 분류 중 정지·알람 | 푸셔 전진 중 정지 → SOL OFF·알람 아님 → 재기동 즉시 분류 재개·CNT_B, 후진 중 정지 → 재기동 시 다시 밀지 않음(CNT_B 그대로), 알람 시 B플래그 해제(리셋 후 그 제품은 A품으로 통과) |
| test_08 자동/수동 전환 | 자동 전원 투입은 전환 아님(버튼 누른 채 켜도 0.5 s 뒤 기동), 정·역 운전 중 수동 전환 → 즉시 정지·알람 없음, 수동에서 기동 버튼 무시, 수동→자동 STATE 0·누르고 있던 기동 버튼 무시, 전환 뒤 첫 기동만 원점(후진 리밋) 필요, LAMP_AUTO·LAMP_RUN |
| test_09 조그 | 전원 투입 때 눌린 조그 무시, 누르는 동안만 운전, 모터 OFF 후 0.5 s, 정·역 동시·조그 중 반대 추가 → OFF, 정지 버튼 중 불가·조그 중 정지 → 즉시 OFF, 푸셔 복귀 전 불가, 누른 채 수동 진입 무시, 자동에서 무시, 분류·카운트·걸림 감시 없음 |
| test_10 수동 푸셔 | 누르는 동안만, 모터 운전 중 불가, 조그와 같은 스캔 → 둘 다 무시·한쪽 떼면 남은 쪽 동작, SOL ON 중 조그 무시, 정지 버튼, 눌린 채 전원 투입·수동 진입·리셋 무시, 수동 전진/후진 2 s 타임아웃 bit3 → 리셋 후 STATE 3 |
| test_11 알람 중 모드 변경 | 수동 중 비상정지·과부하, 알람 중 모드 변경 → STATE 9 유지, 리셋 후 STATE 0 / 3, 알람 중 전환도 첫 기동 원점 필요, 누른 채 리셋한 조그 무시, 조그 중 비상정지 즉시 OFF |
| test_12 분류 중 수동 전환 | 푸셔 전진 중 전환 → SOL·모터 즉시 OFF·알람 없음·B품 기억 해제, 후진 리밋 고장이면 전환 2 s 뒤 bit3, 복귀 중 전환 + 고장 → bit3, 리셋 후 STATE 3 |

### 6.2 실행 방법

로컬 (WSL / Ubuntu):

```bash
sudo apt-get install -y git flex bison autoconf automake build-essential   # 최초 1회
bash scripts/run_tests.sh      # MATIEC를 ~/.cache/matiec 에 받아 빌드(최초 1회) → ST 변환 → gcc → 시나리오 실행
```

- 결과는 `build/test_results.txt`에 저장됩니다(시나리오별 로그: `build/<시나리오>/run.log`). 하나라도 실패하면 종료 코드 1.
- CI: `.github/workflows/test.yml`이 push / pull request마다 같은 `bash scripts/run_tests.sh`를 실행하고(MATIEC 빌드는 캐시), 결과 파일을 아티팩트로 올립니다.

### 6.3 결과 예시

`bash scripts/run_tests.sh` 실행 후 `build/test_results.txt` (WSL Ubuntu, 실제 출력):

```
PASS src_compile scans=1000
PASS test_01_normal_run checks=2598 scans=601
PASS test_02_emergency_stop checks=3536 scans=601
PASS test_03_overload checks=2226 scans=381
PASS test_04_sensor_jam checks=8354 scans=1401
PASS test_05_pusher_timeout checks=5868 scans=1051
PASS test_06_interlock checks=1798 scans=391
PASS test_07_stop_alarm_during_sort checks=7489 scans=1281
PASS test_08_mode_switch checks=5353 scans=751
PASS test_09_jog checks=18365 scans=1701
PASS test_10_manual_pusher checks=20834 scans=2001
PASS test_11_alarm_mode_change checks=6621 scans=801
PASS test_12_switch_during_sort checks=13992 scans=1661
PASS unit_01_motor checks=3142 scans=651
PASS unit_02_cylinder checks=9035 scans=2301
PASS unit_03_alarm checks=1383 scans=461
----
TOTAL: 16 passed, 0 failed
```

## 7. 폴더 구조

```
.
├── src/
│   ├── 10_FB_MotorRevFwd.st    # 부품: 정역 모터 (인터록, 재기동 지연)
│   ├── 20_FB_Cylinder.st       # 부품: 단동 실린더 (리밋 타임아웃)
│   ├── 30_FB_AlarmMgr.st       # 부품: 알람 래치·부저·리셋
│   ├── 40_FB_SortConveyor.st   # 조립: 운전 모드, 상태 머신, 분류 (파일명 순서 = 정의 순서)
│   ├── PRG_Main.st             # I/O 주소 매핑 (AT %IX / %QX / %QW)
│   └── Config.st               # CONFIGURATION / RESOURCE / TASK (10 ms)
├── test/
│   ├── unit_01_motor.st ~ unit_03_alarm.st                         # 부품 FB 단위 테스트
│   ├── test_01_normal_run.st ~ test_07_stop_alarm_during_sort.st   # 자동 운전 시나리오
│   ├── test_08_mode_switch.st ~ test_12_switch_during_sort.st      # 운전 모드 시나리오
│   ├── lib/                    # FB_Assert(판정), FB_CylinderSim(실린더 설비 모델)
│   └── harness/main.c          # 가상 시간 스캔 루프 + PASS/FAIL 판정
├── scripts/run_tests.sh        # 로컬·CI 공통 빌드/테스트 스크립트
├── .github/workflows/test.yml  # GitHub Actions
├── .gitignore / .gitattributes # 빌드 산출물 제외, 줄끝 LF 고정
└── README.md
```

## 8. 제조사 툴로 옮기기

제어 로직은 표준 ST로 된 FB 4개(부품 FB 3개 + 조립 FB `FB_SortConveyor`)에 들어 있으므로, 부품 FB부터 순서대로 붙여 넣고 I/O 매핑만 바꾸면 됩니다. 아래는 각 툴의 일반적인 절차이며, 실제 툴에서 옮겨 보지는 않았습니다.
**LS XG5000**(XGI/XGR, IEC 타입)은 ST 프로그램/펑션블록을 새로 만들어 붙여 넣고, 변수를 글로벌/로컬 변수 창에 `%IX0.0.0` 형식 주소로 등록합니다.
**Siemens TIA Portal**은 SCL FB로 만들되 `TON`/`R_TRIG`를 멀티 인스턴스(IEC_TIMER)로 두고 `T#500ms` 등 리터럴은 그대로 쓰며, 주소는 `%I0.0`/`%Q0.0` 태그 테이블로 옮깁니다.
**Mitsubishi GX Works3**는 ST 언어 FB로 만들고 라벨에 `X0`/`Y0` 디바이스를 할당합니다.
`PRG_Main.st`와 `Config.st`는 각 툴의 I/O 설정·태스크 설정(10 ms 정주기)으로 대체합니다.
