# 공식 앱 업데이트 대응

처음 설치하는 사용자는 [설치 안내](INSTALL.md)의 `sh scripts/install.sh`를 사용하세요. 이 문서는 기존 설치의 공식 앱 버전 변경·런처 교체에 관한 안내입니다. GitHub에서 코드를 받는 것만으로 설치된 런처가 교체되지는 않습니다.

자동 대응은 서명 검사 생략이나 버전·해시 제한 해제가 아닙니다. 공식 앱과 번들 CLI는 언제나 정확한 고정값과 identifier별 strict 서명을 통과해야 실행되며, 새 버전은 이전 대상과 새 대상을 연결한 **검토 기록 하나**로만 이어집니다. 이전 성공 횟수는 새 구간으로 복사하지 않습니다. 직전 구간에 일상 허용이 있었거나 이전 형식의 허용 승계 구간(`carryOver`)에서 확인 방문을 이미 마쳤고, 업무 폴더가 동일하다면 새 구간 동의 시 새 버전·런처에 일상 허용을 즉시 발급합니다(`directCarryOver`). 프로젝트 수동 확인과 확인용 실행·종료 1회를 요구하지 않으며 성공 횟수는 복사하지 않습니다. 폴더 재연결 시에는 기존 확인 방문 1회, 기존 허용이 없으면 수용 시험 두 번과 별도 일상 허용을 유지합니다. 이전 형식의 기록은 그대로 읽고 기존 수용 조건을 유지합니다.

## 흐름

| 단계 | 처리 | 사용자 확인 |
|---|---|---|
| 감지 | 런처 실행 시 고정값 불일치면 업무 앱을 열지 않고 업데이트 요약을 보여 줌. `codex-split update-check work` | 없음 |
| 후보 검증 | `update-work.py`: 서명 확인된 변경만 격리 복사본에 고정값 이력·검토 ID를 추가하고 전체 검사·빌드, 앱 재검사 | 자동 대응 동의 또는 직접 실행 |
| 호환성 확인 | 업무 저장소 분리 표식 정적 점검 + 검토 기록(`REVIEW.json`) | 자동 대응 동의 또는 수동 검토 |
| 배치 | `install-work-update-approved.py`: 런처 미실행, 미해결 방문·거부 보고 없음, 기록 불변, 후보 고정값과 공식 앱 일치(strict)를 확인한 뒤 백업·배타 이동·영수증으로 교체 | 자동 대응 동의 또는 설치 실행 |
| 버전 전환 | 새 런처가 영수증·binding·edge·공식 앱과 기존 허용·업무 폴더를 재검사하고 이전 구간을 불변 보존. 조건이 맞는 자동 대응이면 새 구간의 일상 허용과 업무 창을 자동으로 시작 | 자동 대응 시작 동의 또는 별도 GUI 동의 |
| 수용·일상 | 기존 허용과 동일한 업무 폴더면 바로 일상 사용. 폴더 재연결 시 확인 1회 → 정상 종료, 허용이 없으면 수용 시험 두 번 뒤 별도 일상 허용 | 필요 |
| 실패 복구 | 새 구간 전환 전: `--restore-backup`으로 이전 런처 복원(수동). 전환 후: 이전 런처는 새 기록을 읽지 못해 실행을 막음 | 필요 |

자동 롤백은 없습니다. 공식 앱 버전을 되돌리거나 수정·재서명하지 않습니다.

## 재부팅과 업무 폴더 동일성

업무 폴더는 볼륨 UUID와 inode로 식별합니다. 장치 번호(`st_dev`)는 재부팅·재마운트 뒤 달라질 수 있어 UUID가 있는 기록에서는 동일성 판단에 쓰지 않습니다. 다른 볼륨, 교체된 폴더, 심볼릭 링크, 소유자·권한 변경은 계속 차단합니다.

UUID가 없는 이전 기록은 자동으로 새 기록과 일치시키지 않습니다. 새 구간 시작 시 폴더 5곳의 inode·경로·권한을 확인하고, 장치 번호까지 달라졌다면 이전 방문과 다른 부팅 세션인지 확인합니다. 런처는 기존 볼륨을 자동으로 증명할 수 없음을 알리고 기존 업무 경로의 재연결 동의를 받습니다. 이전 기록은 바이트 그대로 보존하며, 새 구간에 이전 식별자와 확인 당시 부팅 세션을 남깁니다. 동의 없이 기록을 수정하거나 업무 앱을 열지 않습니다.

`codex-split update-directory-check work --json`은 읽기 전용 사전 검사입니다. `unchanged`는 폴더 동일성 일치(첫 방문 전에는 비교할 구간 없음), `confirmation-required`는 런처에서 기존 기록 재연결 확인 필요, `blocked`는 교체 불가입니다. 설치 스크립트는 후보의 이 검사를 배치 전·중 반복하여 실행 불가능한 폴더 상태에서는 교체하지 않습니다. 이 결과는 실행 승인이나 계정 확인을 대신하지 않습니다.

## 자동 대응 (기본 경로)

1. 공식 앱에서 업데이트를 설치합니다.
2. 업무 런처를 열면 서명·identifier가 확인된 새 버전을 감지하고 **자동 대응 및 조건부 업무 창 열기** 동의를 한 번 받습니다. 동의는 이번 업데이트의 새 구간 시작과 조건부 업무 창 열기를 포함합니다. 서명을 확인하지 못하면 제안하지 않습니다.
3. 런처는 `update-work.py --auto --auto-open`을 분리 실행하고 닫힙니다. 이때 원본 폴더 HEAD의 `scripts`와 `Tests/harness_ownership.py`를 비공개 임시 폴더에 꺼내 그 사본을 실행하므로(백업 정리 스크립트도 같음), 커밋되지 않은 업데이트 스크립트 수정은 실행되지 않습니다. 기록과 후보는 원본 폴더의 `.build/work-updates`에 남습니다. Git checkout이 아니면 원본 폴더의 스크립트를 그대로 실행합니다. 스크립트가 빌드 전 미해결 기록·설치 런처와 현재 구간의 일치 여부를 읽기 전용으로 확인한 뒤, 공식 앱 재검사, 업무 저장소 분리 표식(`CODEX_ELECTRON_USER_DATA_PATH`, `CODEX_HOME`, `CODEX_SQLITE_HOME`, `user-data-dir`) 정적 점검, 격리 후보 빌드와 `scripts/check.sh`, 앱 재검사를 하고, 런처가 닫혀 있을 때(최대 10분 대기) 백업·영수증과 함께 교체합니다. 시작·완료·중단은 macOS 알림으로 알리고, 진행 중에는 '업데이트 자동 대응' 창(`.build/codex-split-update-progress`)이 단계와 최근 시험 줄을 보여 줍니다. 이 창은 실행 기록을 읽기만 하므로 닫아도 자동 대응은 계속됩니다. 교체가 끝나면 배포된 후보의 고정값 블록을 원본 폴더의 `Sources/AppTrial.swift`에 반영하고 그 파일만 커밋합니다(작성자는 현재 HEAD 커밋의 작성자, 시각은 UTC, push는 하지 않음). 그래서 다음 후보는 원본 폴더에서 만들어지고, 그동안 원본 폴더에 커밋된 변경이 런처에 들어갑니다. 원본 폴더의 고정값이 배포 이력의 앞부분이면 건너뛴 버전까지 한 번에 따라잡고, 관리 블록 밖은 바꾸지 않습니다. 원본 고정값이 배포 이력과 갈라졌거나 더 새롭거나, 그 파일의 관리 블록 밖에 커밋되지 않은 변경이 있으면 건드리지 않고 `RESULT.json`의 `pinSync`에 사유를 남깁니다. 커밋이 실패하면 파일을 원래대로 되돌립니다.
   첫 공식 앱 검사 전에는 선택된 소스에서 검사 도구만 빌드합니다. 같은 업데이트 실행의 재검사에서는 소스·빌드 스크립트와 검사 실행 파일의 SHA-256이 모두 일치할 때만 빌드를 재사용합니다. 변경되면 다시 빌드하며, 공식 앱 서명·해시 재검사와 후보 전체 시험은 매번 그대로 수행합니다. 이전 교체 뒤 소스의 고정값만 갱신되고 실행 파일에는 옛 고정값이 남아 잘못된 전환 출발점을 기록하는 일을 방지합니다. 빌드가 실패하면 기존 검사 도구로 진행하지 않습니다.
   공통 Swift 소스를 사용하는 검사·런처 빌드는 `-whole-module-optimization -Onone`으로 파일별 반복 분석을 한 번의 컴파일로 묶습니다. 런타임 최적화는 끄고 기존 모든 시험·서명 검사를 유지합니다. 실행 파일 사이의 영구 빌드 캐시는 추가하지 않습니다.
4. 교체가 검증되면 새 런처를 한 번 호출합니다. 새 런처는 해당 교체 영수증과 최초 동의에 묶인 일회용 승인을 확인하고, 미해결 실행이 없으며 직전 일상 허용 또는 이전 carryOver 확인 완료 기록과 업무 폴더가 그대로일 때 새 구간을 시작하고 업무 창을 엽니다. 승인 발급 뒤 120초 또는 최초 동의 뒤 30분이 지나면 자동 실행하지 않습니다. 실행 직전까지 기존 서명·버전·경로·프로세스 검사를 유지합니다. 자동 열기 요청 성공은 실제 창 실행을 뜻하지 않습니다. 조건 불일치 또는 요청 실패 시 업무 창 상태를 확인하고 필요한 경우 런처를 직접 여세요. 폴더 재연결은 기존 확인 1회, 기존 허용이 없으면 수용 시험 두 번과 일상 허용 동의를 유지합니다. 이전 런처에서 시작한 자동 대응이나 `--auto`만 사용한 직접 실행은 자동 열기에 동의한 것으로 간주하지 않습니다.

5. 새 런처가 실제 실행 완료와 프로세스 세대 연결을 기록하고 최초 heartbeat를 저장하면 백그라운드 정리를 시도합니다. 현재 교체의 `previous.app`과 연결된 이전 정상 교체의 백업 하나를 남기고, 그보다 오래된 검증된 교체의 `previous.app`만 삭제합니다. 정리는 업데이트 잠금을 기다리고 영수증·검토 기록·manifest 및 실행 상태를 확인합니다. 연결이 모호하거나, 복원·부분 실패·변조되었거나 실행 중인 백업은 삭제하지 않습니다. `RESULT.json`, `UPDATE.json`, `REVIEW.json`, 업데이트 후보와 업무 기록은 그대로 남습니다. 정리 실패나 확인 불가는 업무 앱에 영향을 주지 않으며 다음 성공 실행에서 다시 시도할 수 있습니다.

`RESULT.json`의 `profileModified`와 `liveTransitionPerformed`는 업데이트 스크립트가 직접 수행한 작업에 대한 값입니다. 자동 열기 요청을 받은 새 런처가 이후 새 구간을 시작하는지, 실제 업무 창이 열리는지는 별도로 확인해야 합니다.

자동 모드의 `REVIEW.json`은 `mode: automatic`이며 항목마다 `automatic`과 실제로 확인한 내용만 적습니다. 공식 변경 내역은 사람이 검토하지 않았다고 명시하고, 저장·인증 분리의 정적 표식을 점검하며 실제 분리를 자동으로 증명하지는 않습니다. 기존 허용과 동일한 폴더면 이전 수용 기록을 근거로 확인 방문을 생략하고, 그 밖에는 사용자 확인을 유지합니다. 같은 공식 버전에서 런처만 바꾸는 경우에는 자동 모드를 쓸 수 없습니다. 분리 표식이 하나라도 없으면 빌드 전에 `blocked-incompatible`로 멈춥니다.

## 수동 경로

수동 교체는 실제 검토를 마친 사용자를 위한 절차입니다. 아래 경로와 해시는 설명용 값이므로 자신의 검사 결과로 바꿔야 합니다. 각 명령이 성공한 경우에만 다음 단계로 진행하세요.

### 1. 교체할 후보 준비

공식 앱 버전이 변경된 경우:

```sh
sh scripts/build.sh
.build/codex-split update-check work --json
python3 scripts/update-work.py
```

`update-check`는 `pinned`일 때 종료 코드 0, 검토 필요 또는 확인 불가일 때 2를 반환합니다. `review-required`인 경우에만 후보 준비로 진행하고, `unverified`라면 원인을 먼저 확인하세요.

`update-work.py`는 검사에 통과한 후보도 **검토 대기 상태에서 종료 코드 2**를 반환합니다. 출력된 실행 폴더의 `RESULT.json`에서 `phase`가 `awaiting-compatibility-review`인지 확인하세요. 이 경우 후보 경로는 `.build/work-updates/<실행 ID>/candidate`, 검토 ID는 `RESULT.json`의 `reviewID`입니다. `blocked-*` 상태를 성공으로 해석하지 마세요.

공식 앱은 그대로이고 CodexSplit 코드만 교체하는 경우에는 검토한 코드가 있는 운영 checkout에서 `sh scripts/check.sh`를 실행합니다. 이때 후보 경로는 **checkout 자체의 절대 경로**, 검토 ID는 JSON `null`입니다. `build.sh`만으로는 업무 GUI 런처가 만들어지지 않습니다. 공식 앱 변경을 자동 처리하는 `--auto`는 이 경우에 사용할 수 없습니다.

### 2. 번들 해시와 검토 기록 준비

다음 명령이 출력하는 값은 번들 manifest 전체의 SHA-256입니다. 실행 파일 하나의 해시와 다릅니다.

```sh
python3 scripts/install-work-update-approved.py --manifest "$HOME/Applications/CodexSplit-work.app"
python3 scripts/install-work-update-approved.py --manifest /absolute/candidate/.build/CodexSplit-work-standalone.app
```

첫 출력은 `--from-manifest-sha256`, 두 번째 출력은 `--to-manifest-sha256` 및 `candidateManifestSHA256`에 사용합니다.

후보에 대한 `REVIEW.json`을 작성합니다. 아래는 **아직 승인되지 않은** 유효한 JSON 양식입니다. 실제 `reviewID`와 해시를 넣고, 여섯 항목을 각각 검토한 후 `result`를 `accepted`로 바꾸고 `evidence`에 근거를 기록하세요. 빈 근거나 `not-reviewed`는 설치 시 거부됩니다. 실행 기록·계정·경로가 포함될 수 있으므로 이 파일을 공개 PR에 첨부하지 마세요.

```json
{
  "schemaVersion": 1,
  "mode": "reviewed",
  "reviewID": "work-update-REPLACE_WITH_CANDIDATE_ID",
  "candidateManifestSHA256": "REPLACE_WITH_CANDIDATE_MANIFEST_SHA256",
  "items": {
    "baseline": {"result": "not-reviewed", "evidence": ""},
    "release-evidence": {"result": "not-reviewed", "evidence": ""},
    "identity": {"result": "not-reviewed", "evidence": ""},
    "storage-auth-ipc": {"result": "not-reviewed", "evidence": ""},
    "preservation-recovery": {"result": "not-reviewed", "evidence": ""},
    "trial-consent": {"result": "not-reviewed", "evidence": ""}
  }
}
```

항목별 검토 요구 사항은 `.build/codex-split update-plan work --json`으로 확인할 수 있습니다. 자동 대응 기록을 사람이 검토한 기록으로 바꾸어 쓰지 마세요.

### 3. 사전 확인 후 교체

업무 앱과 런처를 종료한 뒤 후보·검토 파일의 절대 경로 및 두 manifest 해시를 넣습니다.

```sh
python3 scripts/install-work-update-approved.py --preflight \
  --candidate-root /absolute/candidate \
  --review /absolute/REVIEW.json \
  --from-manifest-sha256 FROM_MANIFEST_SHA256 \
  --to-manifest-sha256 TO_MANIFEST_SHA256
```

사전 확인이 통과하면 같은 인자를 유지하고 `--preflight`만 `--install`로 바꿔 실행합니다. 검토 원본은 교체 폴더의 `REVIEW.json`, 대상과의 연결 기록은 `UPDATE.json`으로 보존됩니다. 교체 완료는 실행 승인이 아니며 새 런처에서 구간 전환과 수용 확인이 필요합니다.

새 구간 전환 전에 이전 런처로 복원하려면 런처가 종료된 상태에서 다음을 사용합니다. 경로는 설치 시 출력한 **교체 영수증**이며, 후보 생성 폴더의 `RESULT.json`과 혼동하지 마세요.

```sh
python3 scripts/install-work-update-approved.py --restore-backup --receipt /absolute/replacement/RESULT.json
```

공식 앱 파일은 복원하지 않습니다. 공식 앱이 이전 고정값과 다르면 이전 런처도 실행을 막습니다. 부분 실패의 상태별 대응은 아래 표를 참고하세요.

## 고정값 이력과 검토 edge

`Sources/AppTrial.swift`의 `WorkAppPins` 관리 블록만 후보에서 바뀝니다.

- `current`: 실행 가능한 유일한 대상. 앱/CLI 버전·build·SHA-256과 `app.asar` SHA-256.
- `history`: 이전 승인 대상. 보존된 설정·실행 기록을 **읽는 데만** 쓰고, 실행·저장소 연결·공식 앱 검사에는 쓸 수 없습니다.
- `updateReviewID`: `history.first → current` edge 하나. 런처는 이 edge와 맞는 이전 구간에서만 버전 전환을 제안합니다.

연속 업데이트: `update-work.py`는 항상 현재 운영 checkout의 **커밋된 코드(HEAD)**를 사용합니다. `Sources`·`Tests`·`scripts`는 HEAD에서, 로컬 전용 `Assets`는 작업 폴더에서 실행 폴더의 `baseline`에 격리 복사하고, `AppTrial.swift`의 관리 고정값 블록만 설치된 후보의 이력(설치 기록이 없으면 작업 폴더의 블록)으로 대체합니다. 커밋되지 않은 변경과 추적되지 않은 파일은 후보에 들어가지 않으며, HEAD 커밋과 제외된 경로는 실행 폴더의 `source.json`에 남습니다. 원본 파일은 바꾸지 않으며, 원본 고정값 동기화가 생략돼도 최신 커밋의 검사·빌드 개선이 다음 후보에 포함됩니다. Git checkout이 아니면 이전처럼 작업 폴더를 사용합니다. 배치는 (1) 교체할 런처가 현재 구간의 런처와 같고 (2) 후보 edge의 시작 버전이 현재 구간 버전과 같을 때만 진행합니다.

업무 설정만 마치고 런처를 아직 한 번도 열지 않은 상태에서 업데이트가 와도 같은 경로로 이어집니다. 이때는 완료된 설정의 버전이 edge 시작점이 되고, 교체 영수증의 이전 런처가 전환 기록에 남습니다.

처음 설정 전에는 `update-work.py --pin-installed`로 설치된 공식 앱 버전을 checkout에 고정합니다. 업무 프로필이 생긴 뒤에는 이 명령을 거부하고 업데이트 경로만 씁니다.

## 실행 중 업데이트

- 업무 창이 열려 있는 동안 공식 앱이 디스크에서 바뀌어도 커널 세대로 종료를 계속 관측합니다. 런처를 다시 누르면 기존 창만 활성화하고 바뀐 사실을 알립니다.
- 종료 뒤 다음 실행은 고정값 불일치로 막고 자동 대응을 제안합니다.
- 검사 도중 파일이 바뀌면 `unverified`가 됩니다. 배치 도중 공식 앱·기록이 바뀌면 교체 절차를 중단합니다. 이미 이전 런처를 이동한 뒤라면 설치 경로가 비어 있거나 새 런처가 게시된 상태일 수 있으므로 아래 부분 실패 표와 영수증을 확인하세요.

교체 전 업무 앱 실행 여부·미해결 실행 차단과 일상 실행의 중복 방지·종료 관측은 유지합니다. `directCarryOver`는 검증된 이전 허용과 동일한 폴더에만 적용하며, 이전 기록·교체 영수증·검토 edge 검증을 생략하지 않습니다.

## 부분 실패

자동화는 교체가 시작된 이후 오류를 `recovery-required`로 기록하고 교체 영수증·백업 경로를 남깁니다. 설치본이 그대로라고 단정하지 않으며, 부분 교체를 자동으로 재시도하지 않습니다. 알림 전송·진행 창 실행 실패는 설치 결과를 바꾸지 않습니다. 빌드 전 검사에서 차단되면 `blocked-preflight`로 종료하고 후보 전체 시험을 시작하지 않습니다. 설치 직전의 잠금·기록·공식 앱·폴더 검사는 그대로 반복합니다.

`--bind-update`는 `recovery-required` 및 이전 형식의 `blocked-install` 후보도 복구할 수 있지만, 영수증이 `verified`이고 설치본·백업·후보 manifest와 검토 기록이 모두 일치해야 합니다. 복구 대상 상태는 신규 배치 승인으로 사용할 수 없습니다. binding 파일은 임시 파일을 동기화한 뒤 배타 게시하며, binding 후 실행 상태 저장만 실패한 경우에는 이미 게시된 binding까지 대조해 재시도합니다. 복구 성공 시 실행 기록도 `installed`로 갱신합니다.

| 중단 지점 | 상태 | 복원 |
|---|---|---|
| staging까지 | 설치본 그대로, workspace에 `staged` 기록 | 조치 불필요 |
| 이전 런처 이동 후(`oldMoved`) | 설치 경로 비어 있음, `previous.app` 보존 | `previous.app`을 설치 경로로 이동(수동) |
| 게시 후 검증 전(`published`) | 새 런처 설치, 백업 보존 | 원인 확인 후 수동 복원 또는 재검증 |
| binding 기록 실패 | 영수증 `verified`, `UPDATE.json` 없음 → 런처는 전환을 제안하지 않음 | `--bind-update` 또는 `--restore-backup` |
| 복원 중 중단 | `RESTORE.json` `restoring` | `previous.app`을 설치 경로로 이동(수동). 복원 기록이 있는 영수증은 증거로 쓰지 않음 |
| 전환 후 | 새 구간 기록, 이전 구간은 불변 보존본 | 이전 런처 복원은 실행을 막을 뿐이므로 상태 확인 후 별도 판단 |

## 검증

- `Tests/work_update_transition.sh`: 런처만 교체/버전 업데이트 전환, 보존본 바이트 유지, 이전 성공·허용 비승계, 미해결 실행·거부 보고·root 교체·동의 만료·검사 실패 차단, 보존본 변조·알 수 없는 필드 거부, 영수증 탐색.
- `Tests/work_update_candidate_stage.py`: 실제 소스를 복사해 고정값을 바꾸고 컴파일. 후보가 이전 버전 기록을 읽되 실행·저장소 연결·공식 앱 검사에는 쓰지 못함.
- `Tests/work_update_install.py`, `Tests/launcher_replacement_test.py`: 설치·교체·binding·검토 누락·미해결 실행·런처 실행 중·배치 중 변경·후보 위치 위조·아이콘 유지·복원.
- `Tests/work_backup_prune.py`: 격리된 교체 이력으로 백업 두 개 보존, 검증·프로세스·복원 예외, 업데이트 잠금 및 재시도를 검사합니다. 실제 백업은 삭제하지 않습니다.
- `Tests/work_update_automation.py`, `Tests/work_update.sh`, 전체 `scripts/check.sh`.

실제 공식 앱 업데이트와 수용 시험은 자동 시험과 별개입니다.
