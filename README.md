# 소형 분류 컨베이어 PLC 제어 (IEC 61131-3 ST)

> **정/역 컨베이어 + B품 푸셔 분류 라인**을 표준 IEC 61131-3 ST로 제어한 프로그램입니다.
> 비상정지·과부하·센서 이상(걸림, 실린더 리밋 타임아웃) 알람과 정역 인터록을 포함합니다.
> 실제 PLC 없이 **MATIEC(ST→C) + gcc**로 빌드해 시나리오 테스트를 자동 실행하며, 같은 스크립트가 GitHub Actions에서 돕니다.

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
  Lamp  : LAMP_RUN  LAMP_ALARM  BUZZER           Motor protect : OL_OK (95-96, b)
```

- 제품이 입구를 지날 때 판별 센서로 A/B를 기억하고, 분기 위치에서 B품이면 컨베이어를 세운 뒤 푸셔로 밀어냅니다.
- 역회전은 걸린 제품을 빼기 위한 조작용이며, 역회전 중에는 분류·카운트를 하지 않습니다.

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
| MC_FWD | OUT BOOL | %QX0.0 | | 정회전 전자접촉기 |
| MC_REV | OUT BOOL | %QX0.1 | | 역회전 전자접촉기 |
| SOL_PUSH | OUT BOOL | %QX0.2 | | 푸셔 솔레노이드(단동, OFF=후진) |
| LAMP_RUN | OUT BOOL | %QX0.3 | | 운전 램프 |
| LAMP_ALARM | OUT BOOL | %QX0.4 | | 알람 램프 |
| BUZZER | OUT BOOL | %QX0.5 | | 부저 |
| ALARM_CODE | OUT WORD | %QW1 | | bit0 비상정지, bit1 과부하, bit2 입구 걸림, bit3 푸셔 타임아웃 |
| CNT_A, CNT_B | OUT UINT | (내부) | | 양품 / B품 수량 |
| STATE | OUT INT | (내부) | | 현재 상태 번호 |

비상정지·정지·과부하는 **b접점(정상 시 TRUE)** 으로 받아, 단선 시에도 안전 측(정지)으로 동작합니다.

## 3. 시퀀스

### 3.1 운전 상태 전이

```
                    PB_START_FWD 단독 + 기동 조건
              ┌────────────────────────────────────►┌─────────────┐
              │◄────────────────────────────────────│ 1 RUN_FWD   │
              │            PB_STOP OFF               └─────────────┘
         ┌─────────┐
         │ 0 STOP  │       PB_START_REV 단독 + 기동 조건
         └─────────┘──────────────────────────────►┌─────────────┐
              ▲  ◄─────────────────────────────────│ 2 RUN_REV   │
              │            PB_STOP OFF              └─────────────┘
              │
              │ PB_RESET ↑ + 모든 원인 해소
         ┌─────────┐
         │ 9 ALARM │◄── 어느 상태에서든 알람 비트 발생 시 즉시
         └─────────┘
```

| 현재 상태 | 조건 | 다음 상태 | 출력 |
|---|---|---|---|
| 0 STOP | 기동 조건 성립 + PB_START_FWD만 ON | 1 RUN_FWD | MC_FWD, LAMP_RUN |
| 0 STOP | 기동 조건 성립 + PB_START_REV만 ON | 2 RUN_REV | MC_REV, LAMP_RUN |
| 0 STOP | 정·역 버튼 동시 ON | 0 STOP (무시) | — |
| 1 RUN_FWD / 2 RUN_REV | PB_STOP = FALSE | 0 STOP | 모든 모터·솔레노이드 OFF |
| 1 RUN_FWD / 2 RUN_REV | 반대 방향 기동 버튼 | 유지 (무시) | — |
| 어느 상태든 | 알람 비트 발생 | 9 ALARM | 모터·SOL·LAMP_RUN OFF, LAMP_ALARM·BUZZER ON |
| 9 ALARM | PB_RESET 상승 에지 + 모든 원인 해소 | 0 STOP | 알람 램프·부저 OFF (자동 재기동 없음) |

**기동 조건**: STOP 상태, EMG_STOP·OL_OK·PB_STOP 정상, 알람 없음, **모터(MC_FWD·MC_REV) OFF 후 0.5 s 경과**(전원 투입 직후 포함).
기동 버튼은 레벨 입력으로 처리하고, 상태 변수가 자기유지 역할을 합니다.

### 3.2 분류 서브시퀀스 (RUN_FWD에서만)

| 단계 | 동작 | 다음 단계로 가는 조건 |
|---|---|---|
| SORT_IDLE | 컨베이어 운전(MC_FWD ON). SEN_ENTRY ↑ 에서 SEN_TYPE_B 값을 B플래그로 기억 | SEN_DIVERT ↑ 이고 B플래그 = TRUE |
| SORT_PUSH | 컨베이어 정지(상태는 RUN_FWD, LAMP_RUN 유지), SOL_PUSH ON | LS_PUSH_EXT ON → **CNT_B + 1**, B플래그 해제 |
| SORT_RETURN | SOL_PUSH OFF(후진) | LS_PUSH_RET ON → SORT_IDLE(MC_FWD 재가동) |

- A품(B플래그 = FALSE): 분기 센서를 지나 **SEN_DIVERT ↓ 에서 CNT_A + 1**.
- 정지 시에는 분류 단계만 초기화(SOL_PUSH OFF → 푸셔 후진, 알람 아님)하고 제품 기억(B플래그)은 유지해 재기동 후 분류를 이어 갑니다.
- **분류 도중 정지 후 재기동**: 정회전 기동 시 B플래그 = TRUE이고 SEN_DIVERT = TRUE(B품이 분기 위치에 그대로 있음)이면 상승 에지를 기다리지 않고 바로 SORT_PUSH부터 다시 시작해 B품을 놓치지 않습니다.
- B플래그는 전진 리밋 도달(CNT_B + 1) 시점에 해제합니다. 후진 중 정지 후 재기동해도 같은 제품을 다시 밀거나 두 번 세지 않습니다.
- 역회전 진입·알람 시에는 제품 기억(B플래그)까지 지웁니다(제품 위치를 믿을 수 없으므로).

## 4. 인터록·안전 조건

### 4.1 인터록

| 항목 | 구현 |
|---|---|
| 정역 상호 배타 | MC_FWD와 MC_REV는 상태 번호에서 하나만 나오며, MC_REV는 MC_FWD가 OFF일 때만 ON (테스트가 매 스캔 확인) |
| 정역 동시 입력 | 같은 스캔에 PB_START_FWD·PB_START_REV 둘 다 ON이면 어느 쪽도 기동 안 함 |
| 운전 중 반대 방향 입력 | 무시. 방향 전환은 정지 → 0.5 s 경과 → 반대 방향 기동 |
| 재기동 지연 | 모터 OFF 후 0.5 s 동안 기동 금지 (역전 제동 전류·기계 충격 방지) |
| 하드웨어 인터록(권장) | 실제 배선에서는 MC_FWD/MC_REV 상호 b접점 인터록을 함께 구성 |

### 4.2 알람 (발생 즉시 STATE = 9, 모터·SOL·LAMP_RUN OFF, LAMP_ALARM·BUZZER ON, 비트 래치)

| bit | 알람 | 발생 조건 | 리셋 가능 조건 |
|---|---|---|---|
| 0 | 비상정지 | EMG_STOP = FALSE (어느 상태든, 최우선) | EMG_STOP 해제(TRUE) |
| 1 | 과부하 트립 | OL_OK = FALSE (어느 상태든) | 열동계전기 복귀(TRUE) |
| 2 | 입구 센서 걸림 | RUN_FWD 중 SEN_ENTRY가 5 s 넘게 연속 ON | SEN_ENTRY = FALSE (제품 제거) |
| 3 | 푸셔 타임아웃 | SOL_PUSH ON 후 2 s 안에 LS_PUSH_EXT 미도달, 또는 OFF 후 2 s 안에 LS_PUSH_RET 미도달 (리밋 고장·실린더 고착) | LS_PUSH_RET = TRUE (후진 위치 복귀) |

**리셋 규칙**: PB_RESET 상승 에지에서
- 모든 원인 해소(EMG_STOP, OL_OK, SEN_ENTRY = FALSE, LS_PUSH_RET) → ALARM_CODE = 0, 램프·부저 OFF, STATE = 0 STOP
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
 src/*.st (Config 제외)  +  test/lib/*.st  +  test/test_0N_*.st  +  자동 생성 CONFIGURATION(10 ms TASK)
                                   │  iec2c (MATIEC: ST -> C)
                                   v
                     C 코드 + test/harness/main.c  --gcc-->  시나리오별 실행 파일 1개
```

- `test/test_0N_*.st`: 시나리오 PROGRAM. 제어 FB를 `dut` 인스턴스로 매 스캔 호출하며, 시각별로 입력을 넣고 기대값을 확인합니다.
- `test/lib/`: `FB_Assert`(판정: 확인 수·실패 수 집계), `FB_CylinderSim`(푸셔 실린더 설비 모델: SOL에 따라 리밋 입력을 만들고 고착·리밋 고장을 주입).
- `test/harness/main.c`: 제어 로직 없음. 10 ms 가상 시간으로 스캔 루프를 돌리고, 판정 변수(`%MW100` 실패 수, `%MD100` 확인 수, `%MX100.0` 완료)만 읽어 PASS/FAIL과 종료 코드를 정합니다.
- 첫 단계 `src_compile`: `src/` 전체(Config 포함)를 단독으로 빌드해 1000스캔 실행합니다.
- 모든 시나리오에서 **매 스캔 MC_FWD·MC_REV 동시 ON 없음**을 확인합니다. 시간 기대값은 경계 ±1스캔을 피해 창으로 확인합니다(예: 0.5 s → 0.4 s엔 OFF, 0.6 s엔 ON).

| 시나리오 | 확인 내용 |
|---|---|
| test_01 정상 운전 | 전원 투입 후 0.5 s 기동 금지, 자기유지, A품 통과·CNT_A, B품 정지→푸셔→복귀→재가동·CNT_B, 정지 후 자동 재기동 없음, 정지 버튼 누른 채 기동 무시 |
| test_02 비상정지 | 즉시 전체 OFF·알람 래치, 비상정지 중 리셋은 부저만 OFF, 해제 후 리셋, 자동 재기동 없음, 기동 버튼 누른 채 리셋 → 기동 안 됨, 푸셔 전진 중 비상정지 → SOL 즉시 OFF |
| test_03 과부하 | 정회전 중 트립·래치·리셋(상승 에지에서만), 기동 버튼 누른 채 리셋 → 기동 안 됨, 역회전 중 트립 |
| test_04 입구 걸림 | 4.8 s 정상 / 5.2 s 알람 bit2, 센서 ON 중 리셋 불가, 역회전 중에는 걸림 감시 없음 |
| test_05 푸셔 타임아웃 | 실린더 고착(전진 리밋 미도달), 후진 리밋 고장 각각 1.8 s 정상 / 2.2 s 알람 bit3, 리밋 복구 전 리셋 불가 |
| test_06 정역 인터록 | 동시 입력 무시, 운전 중 반대 입력 무시, 정지 후 0.5 s 재기동 지연 |
| test_07 분류 중 정지·알람 | 푸셔 전진 중 정지 → SOL OFF·알람 아님 → 재기동 즉시 분류 재개·CNT_B, 후진 중 정지 → 재기동 시 다시 밀지 않음(CNT_B 그대로), 알람 시 B플래그 해제(리셋 후 그 제품은 A품으로 통과) |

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
----
TOTAL: 8 passed, 0 failed
```

## 7. 폴더 구조

```
.
├── src/
│   ├── FB_SortConveyor.st      # 제어 로직 기능 블록 (상태 머신, 인터록, 분류, 알람)
│   ├── PRG_Main.st             # I/O 주소 매핑 (AT %IX / %QX / %QW)
│   └── Config.st               # CONFIGURATION / RESOURCE / TASK (10 ms)
├── test/
│   ├── test_01_normal_run.st ~ test_07_stop_alarm_during_sort.st   # ST 시나리오 테스트
│   ├── lib/                    # FB_Assert(판정), FB_CylinderSim(실린더 설비 모델)
│   └── harness/main.c          # 가상 시간 스캔 루프 + PASS/FAIL 판정
├── scripts/run_tests.sh        # 로컬·CI 공통 빌드/테스트 스크립트
├── .github/workflows/test.yml  # GitHub Actions
├── .gitignore / .gitattributes # 빌드 산출물 제외, 줄끝 LF 고정
└── README.md
```

## 8. 제조사 툴로 옮기기

제어 로직은 표준 ST로 된 FB 하나(`FB_SortConveyor`)에 모여 있으므로 본문을 그대로 붙여 넣고 I/O 매핑만 바꾸면 됩니다. 아래는 각 툴의 일반적인 절차이며, 실제 툴에서 옮겨 보지는 않았습니다.
**LS XG5000**(XGI/XGR, IEC 타입)은 ST 프로그램/펑션블록을 새로 만들어 붙여 넣고, 변수를 글로벌/로컬 변수 창에 `%IX0.0.0` 형식 주소로 등록합니다.
**Siemens TIA Portal**은 SCL FB로 만들되 `TON`/`R_TRIG`를 멀티 인스턴스(IEC_TIMER)로 두고 `T#500ms` 등 리터럴은 그대로 쓰며, 주소는 `%I0.0`/`%Q0.0` 태그 테이블로 옮깁니다.
**Mitsubishi GX Works3**는 ST 언어 FB로 만들고 라벨에 `X0`/`Y0` 디바이스를 할당합니다.
`PRG_Main.st`와 `Config.st`는 각 툴의 I/O 설정·태스크 설정(10 ms 정주기)으로 대체합니다.
