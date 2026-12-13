<div align="center">

# EdgeCompanion

Corsair XENEON EDGE용 macOS 전용 통합 앱입니다.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#요구-사항)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-555555)](#요구-사항)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) · **한국어**

<img src="docs/dashboard.png" alt="XENEON EDGE에 띄운 EdgeCompanion 대시보드: 터미널, 시계, 온도, 메모리, 런처, CPU, Claude Code·Codex 사용량, 오디오 출력, 시스템 정보" width="100%">

</div>

macOS용 iCUE는 XENEON EDGE를 지원하지 않습니다. 터치가 다른 화면을 누르고, 패널 설정도 바꿀 수
없습니다. EdgeCompanion은 이 두 가지를 처리하고, Edge를 대시보드로 쓸 수 있게 합니다. Corsair와
관계없는 비공식 프로젝트입니다.

## 기능

- 터치 입력을 Edge 좌표에 맞춥니다. 탭, 더블탭, 관성 스크롤, 누른 뒤 끌기, 길게 눌러 우클릭을
  지원합니다. 대시보드를 터치할 때는 마우스 커서가 움직이지 않습니다.
- 대시보드 위젯: 시계, 코어별 CPU, GPU, 메모리, 네트워크·디스크, 온도, 전원과 블루투스 기기
  배터리, Claude Code·Codex 사용 한도, 볼륨과 출력 장치, 타이머(±1분), 앱 런처, 시스템 정보, 전체 높이의
  터미널 위젯을 제공합니다.
- 시계 위젯은 디지털, 아날로그, 플립, 이진 네 가지 모양과 12·24시간 형식을 지원하고, 초와 날짜는 끌 수
  있습니다. 세계 시계(최대 4개), 주차, 올해의 며칠째, 시간대, 현재 날씨, 일출·일몰, 달의 모양을 크기에
  들어가는 만큼 함께 보여 줍니다. 아날로그는 클래식, 미니멀, 기차역, 로마 숫자, 파일럿, 다이버, 선버스트,
  링 여덟 가지 문자판이 있습니다. 설정 → 대시보드 → 시계 위젯에서 고릅니다.
- 시계 위젯의 두 번째 페이지에 Apple Music 재생 화면이 있습니다. 앨범 아트, 곡 정보, 진행 바(탭해서
  이동), 재생 버튼을 보여 줍니다. 음악이 재생되면 시계보다 먼저 나오고, 재생을 멈추면 시계로 돌아갑니다.
- 캘린더 위젯은 앞으로 2주의 일정과 날짜별 일정이 표시된 달력을 Mac 캘린더 앱의 계정(iCloud, Google, Exchange
  등)에서 읽어 보여 줍니다. 날짜를 탭하면 그날 일정이, 일정을 탭하면 캘린더 앱이 열립니다. 보여 줄 캘린더는
  설정 → 대시보드 → 캘린더 위젯에서 고릅니다.
- Spotify 위젯은 앨범 아트(탭하면 Spotify 열기), 곡 정보, 진행 바(탭해서 이동), 재생 버튼과 볼륨
  (드래그하거나 탭하는 슬라이더, 작은 1×1에서는 − / +)을 보여 줍니다. Spotify 데스크톱 앱에서
  읽으며, Spotify를 스스로 실행하지 않습니다.
- 웹페이지 위젯은 설정한 주소의 페이지를 띄우고, 앱을 다시 켜도 로그인 상태를 유지합니다.
- 사진·영상 위젯은 여러 개 넣을 수 있고, 사진, GIF, 영상을 카드에 꽉 채워 소리 없이 끝없이 반복
  재생합니다. Edge가 꺼져 있으면 재생을 멈추고, 탭하면 멈추거나 이어서 재생합니다. Apple 사진 앱의
  앨범이나 폴더(iCloud 사진과 공유 앨범 포함)를 슬라이드쇼로 보여 줄 수도 있으며, 탭하면 다음 사진으로
  넘어갑니다.
- 잠자기 위젯은 맥과 디스플레이를 1, 4, 8, 24시간 동안 깨어 있게 합니다(`caffeinate -d`와 같음).
  위젯을 위로 밀고 한 번 더 탭하면 맥을 잠재웁니다.
- 날씨 위젯은 설정 → 대시보드 → 날씨에서 고른 지역의 현재 날씨, 시간별 예보, 일별 예보를 °C나 °F로
  보여 줍니다. 계정이나 API 키는 필요 없습니다.
- Discord 위젯은 설정 없이도 통화 중인지 보여 줍니다. 내 Discord 앱을
  연결하면 채널, 참여자, 말하는 사람까지 보여 주고 Discord 음소거, 헤드셋 음소거, 나가기를 다룹니다.
- Mac 알림을 Edge에 띄웁니다(선택). 알림 배너가 뜨면 대시보드를 흐리게 하고 2초쯤 크게 보여 줍니다.
- 위젯 크기는 1×1, 2×1, 1×2, 2×2입니다. 대시보드 페이지를 여러 개 만들 수 있고, 위젯 안에도
  페이지가 있습니다. 배치는 설정의 편집기에서 바꿉니다.
- DDC/CI로 패널의 화이트 밸런스를 설정합니다. 값이 패널에 저장되므로 앱을 종료해도 유지됩니다.
  D65 프리셋으로 출고 상태의 푸른 흰색을 보정합니다.
- 대시보드 모드에서는 마우스 커서가 Edge로 들어가지 않고(<kbd>Option</kbd>을 누르면 들어감), Dock도
  Edge로 옮겨지지 않습니다. Edge로 간 다른 앱 창은 메인 화면으로 옮깁니다.
- 패널을 시리얼 번호로 구분하고, 다시 연결하거나 잠자기에서 깨어나면 설정을 다시 적용합니다.
- 대시보드가 보일 때 CPU 한 코어의 1~2% 정도를 사용합니다. Edge가 꺼져 있거나 분리되면 측정을
  멈춥니다.
- 영어와 한국어 UI를 지원합니다.

## 위젯

<p align="center">
  <img src="docs/widgets.png" alt="대시보드 위젯: 시계, 온도, 메모리, 런처, CPU, Claude Code·Codex 사용량, 볼륨, 시스템 정보, 전원, 네트워크, 반복 재생 영상, GPU, 통화 중인 Discord, 잠자기 위젯, 타이머" width="100%">
</p>

## 사용 모습

<p align="center">
  <img src="docs/setup.jpg" alt="모니터 아래에 놓은 XENEON EDGE에서 실행 중인 EdgeCompanion 대시보드" width="85%">
</p>

## 요구 사항

- Apple Silicon Mac, macOS 14 이상 (macOS 26, MacBook Air M5 15형에서 테스트됨)
- USB-C(DisplayPort Alt Mode)로 연결한 XENEON EDGE (DDC/CI 사용)
- Xcode 또는 Command Line Tools (Swift 6)

## 설치

아직 배포용 빌드는 없습니다. 소스에서 빌드합니다.

```sh
git clone https://github.com/Seol-JY/xeneon-edge-companion.git
cd xeneon-edge-companion
scripts/make-cert.sh            # 최초 1회: 로컬 자체 서명 인증서 생성
scripts/build-app.sh --install  # 빌드 후 ~/Applications에 복사하고 실행
```

macOS는 개인정보 권한을 코드 서명에 연결합니다. 로컬 인증서로 서명하면 다시 빌드해도 권한이
유지되고, 임시(ad-hoc) 서명이면 빌드할 때마다 다시 허용해야 합니다. 다른 인증서를 쓰려면
`SIGN_ID`를 지정하거나 `.signing-identity` 파일에 이름을 적습니다. 번들 ID는 `BUNDLE_ID`로 바꿀 수
있습니다.

처음 실행할 때 요청하는 권한:

| 권한 | 용도 |
|---|---|
| 입력 모니터링 | 터치 컨트롤러 읽기 |
| 손쉬운 사용 | 다른 앱 창 터치, 포인터 가드, 창 이동 |
| 자동화(Music) | Apple Music의 앨범 아트, 재생 위치, 재생 버튼. 처음 음악을 재생할 때 요청하며, 허용하지 않아도 곡 정보는 보입니다 |
| 캘린더 | 캘린더 위젯의 일정. 위젯이나 설정에서 허용하기를 누를 때 요청하며, 허용하지 않아도 달력은 보입니다 |
| 자동화(Spotify) | Spotify 위젯의 앨범 아트, 재생 위치, 재생 버튼, 볼륨. 위젯이 실행 중인 Spotify를 처음 볼 때 요청합니다 |
| 사진 | 사진 앨범을 보여 주는 사진·영상 위젯. "사진 앨범…"을 처음 누를 때 요청합니다 |

## 사용법

메뉴 막대 메뉴에서 Edge와 터치 상태를 확인하고, 대시보드 모드와 일반 모니터 모드를 전환하고, 색
프리셋을 적용하고, 설정을 엽니다.

- 손가락을 움직이면 스크롤, 잠시 누른 뒤 움직이면 드래그, 누른 채로 있으면 우클릭입니다.
- 대시보드에서 옆으로 밀면 페이지가 바뀝니다. 아래에 점이 있는 위젯은 자체 페이지가 있으며, 위젯
  위에서 밀거나 점을 누릅니다.
- 설정 → 대시보드 → 위젯 배치에서 타일을 끌어 순서를 바꾸고, 타일을 눌러 크기 변경, 다른 페이지로
  이동, 삭제를 합니다. 빈 칸이 필요하면 "빈 공간" 타일을 씁니다.
- 배치 위의 페이지 탭을 끌면 페이지 순서가 바뀝니다. Edge에는 보고 있던 페이지가 그대로 나옵니다.
- 웹페이지 위젯: 설정 → 대시보드 → 웹페이지 위젯에서 주소와 확대 비율을 정합니다. "확인하기"를 누르면
  메인 화면에 같은 페이지를 창으로 열며, 로그인이 필요할 때 씁니다. 위젯과 쿠키를 함께 씁니다. 링크를
  따라 다른 페이지로 가면 위젯에 홈 버튼이 나타납니다.
- 사진·영상 위젯: 위젯 배치에서 타일을 누른 뒤 "파일 선택…"을 누릅니다. 파일은
  `~/Library/Application Support/EdgeCompanion/Media`에 복사되므로 원본을 옮기거나 지워도 됩니다.
  "채우기"는 카드에 맞춰 자르고, "맞추기"는 전체를 보여 줍니다.
  "사진 앨범…"을 누르면 파일 대신 앨범, 폴더(안에 있는 모든 앨범), 공유 앨범을 고르고 전환 간격과 무작위
  순서를 정합니다. 쓰던 파일은 지우지 않으며, "파일로 돌아가기"를 누르면 다시 보여 줍니다. 정지 사진만 보여 주며, 앨범이 바뀌면 5분쯤 뒤 다음 사진으로 넘어갈 때 반영합니다. macOS는 앱에 시스템 사진
  보관함만 열어 줍니다. 다른 `.photoslibrary`를 쓰려면 사진 앱에서 연 다음 설정 → 일반 → 시스템 사진
  보관함으로 사용을 누릅니다. iCloud 사진은 사진 앱의 설정 → iCloud에서 iCloud 사진(과 공유 앨범)을
  켜야 나옵니다.
- Discord 위젯: 그대로 동작합니다. 참여자까지 보려면 설정 → 대시보드 → Discord → 연결 방법을
  따릅니다. Discord는 음성 정보를 앱의 테스터에게만 열어 주기 때문에, 각자 개발자 페이지에서 앱을
  만들고 OAuth2 Redirects에 `http://localhost`를 추가한 다음, Client ID와 Client Secret을 붙여 넣고
  Discord 앱에서 승인해야 합니다. 연결 후 위젯의 두 번째 페이지에서 마이크와 사운드 출력 장치를
  확인하고 변경할 수 있습니다.
- 터미널 위젯: 배치 편집기에서 하나만 추가할 수 있으며 다른 위젯처럼 페이지를 옮기거나 삭제할 수 있습니다. 높이는 두 행 전체로 고정되고, 너비와 글자 크기는 설정 → 대시보드 → 터미널에서 조절합니다. 페이지를 전환해도 세션은 유지됩니다.
- Edge 알림: 설정 → 대시보드 → 알림에서 켭니다. 실제로 Mac에 뜬 배너만 인식하므로 집중 모드,
  배너를 끈 앱, "미리보기 표시" 설정이 Mac과 똑같이 적용됩니다.
- tmux가 설치되어 있으면 터미널이 별도 tmux 서버에서 실행되어 앱을 다시 시작해도 유지됩니다. 다른
  터미널에서는 `tmux -L edge attach -t edge`로 접속합니다.

### Claude Code와 Codex 사용량

사용량 위젯은 두 도구의 5시간 한도와 주간 한도를 표시합니다. 로그인 토큰은 읽지 않습니다.

- Claude Code 2.1.80 이상은 설정된 상태줄(status line) 명령에 사용 한도 정보를 전달합니다. 설정 →
  대시보드 → 사용량 → 연결을 누르면 EdgeCompanion이 그 명령으로 등록됩니다. 등록 전에
  `~/.claude/settings.json`을 백업하며, 이미 다른 상태줄이 있으면 바꾸지 않습니다. 저장하는 값은
  사용률과 초기화 시각뿐이고, Claude Code 상태줄에는 `5h 12% · 7d 30%`가 표시됩니다.
- Codex는 Codex CLI의 `app-server`에 `account/rateLimits/read`를 요청합니다. 인증 요청은 CLI가 직접
  보냅니다. CLI가 없으면 마지막 세션 기록을 사용합니다.

Anthropic 약관은 Claude 구독의 OAuth 토큰을 다른 앱에서 쓰는 것을 허용하지 않으므로, 상태줄 방식을
사용합니다.

### 색 설정

설정 → 색상에서 패널의 RGB 게인을 씁니다(0x14로 고른 User 1 프리셋에서 VCP 0x16, 0x18, 0x1A).
그 밖의 VCP 코드는 쓰지 않습니다. 버튼이 없는 패널을 꺼 버릴 수 있는 입력 전환, 전원, 공장 초기화도
여기에 포함됩니다. 밝기는 MonitorControl 같은 도구로 조절합니다.

## 개인정보와 보안

- 네트워크 요청은 켜 둔 기능에서만 보냅니다. 웹페이지 위젯은 설정한 페이지를 불러오고, 앨범 아트가
  없는 Apple Music 곡은 커버를 찾기 위해 곡명과 아티스트를 Apple의 iTunes Search API로 보냅니다.
  사용량 위젯이 표시될 때 Codex CLI가 자체 요청을 보냅니다. Discord를 연결하면 discord.com에서
  토큰을 받고, 프로필 사진을 Discord CDN에서 불러옵니다.
- Discord 정보는 데스크톱 앱의 로컬 RPC 소켓으로 읽고, Client Secret과 토큰은 로그인 키체인에
  저장합니다. 연결하지 않으면 Core Audio에서 어떤 앱이 마이크를 쓰는지만 확인합니다.
- 알림 배너는 손쉬운 사용 권한으로 화면에 보이는 내용만 읽습니다. 읽은 내용은 이 Mac 밖으로
  나가지 않습니다.
- 날씨 위젯은 [Open-Meteo](https://open-meteo.com/)를 씁니다(데이터 라이선스 CC BY 4.0). 지역을 검색하면
  입력한 검색어를 보내고, 이 위젯이나 날씨를 켠 시계가 화면에 있는 동안 15분마다 고른 지역의 좌표를 보냅니다. Mac의 위치는
  읽지 않습니다.
- Apple Music 정보는 Music 앱의 알림과 AppleScript로 읽습니다. macOS가 처음 한 번 자동화 권한을
  묻습니다.
- 캘린더 일정은 캘린더 위젯이 화면에 있을 때만 Apple의 EventKit으로 읽습니다. 이 Mac 밖으로 나가지 않고,
  일정을 바꾸지 않습니다.
- Spotify 정보도 실행 중일 때만 데스크톱 앱의 알림과 AppleScript로 읽습니다. 볼륨은 Spotify의
  sound volume(0–100)을 쓰며 앱을 실행하지 않습니다. 커버는 Spotify 이미지 CDN에서 불러오고,
  자동화 권한이 없으면 Spotify의 공개 oEmbed 페이지에서 찾습니다. Spotify Web API는 쓰지 않습니다.
- Claude Code를 연결하면 `~/.claude/settings.json` 옆에 시각이 붙은 백업을 만든 뒤 파일을 다시
  저장합니다. 연결을 해제하면 해당 항목을 지웁니다.
- Codex CLI가 없을 때는 최신 Codex 세션 기록에서 `rate_limits` 항목만 읽습니다.
- 설정은 사용자 기본값(user defaults)에, 로그는 `~/Library/Logs/EdgeCompanion`에 저장합니다.
- 사진 앨범은 앨범을 지정한 위젯에서만 Apple의 PhotoKit으로 읽고, 보관함의 내용은 바꾸지 않습니다.
  iCloud에만 있는 사진은 차례가 되면 macOS가 내려받습니다. 저장하는 값은 앨범의 식별자와 이름뿐입니다.
- SMC 센서, DDC, 터치 컨트롤러에 직접 접근해야 해서 샌드박스를 쓰지 않습니다.
- 일부 기능은 macOS 비공개 API(`IOAVService`를 통한 DDC, 백그라운드 커서 숨김)를 씁니다. 모두 선택
  기능이며, 실패해도 앱은 계속 동작합니다.

## 자주 묻는 질문

<details>
<summary><b>멀티터치가 되나요?</b></summary>

되지 않습니다. 패널 펌웨어가 Windows에서만 멀티터치를 켜고 macOS에서는 한 지점만 보고하므로,
모든 제스처는 한 손가락 기준입니다.
</details>

<details>
<summary><b>다른 앱이 터치 장치를 사용 중이라고 나옵니다.</b></summary>

터치 컨트롤러는 한 번에 한 앱만 열 수 있습니다. 다른 XENEON EDGE 터치 드라이버를 종료하십시오.
</details>

<details>
<summary><b>로그는 어디에 있나요?</b></summary>

`~/Library/Logs/EdgeCompanion/EdgeCompanion.log`와 설정 → 진단에서 확인할 수 있습니다.
</details>

## 개발

```
Sources/EdgeCore        단위 테스트가 있는 로직: 터치 리포트, 제스처, 좌표 변환, DDC 패킷, 포인터·그리드 계산
Sources/EdgeCompanion   앱: 디스플레이, 색, 터치, 포인터 가드, 대시보드, 센서, 사용량, 설정
Tests/EdgeCoreTests     단위 테스트 (swift-testing)
scripts/                빌드, 서명, 테스트 스크립트
```

```sh
scripts/test.sh                                   # 단위 테스트
```

## 참고한 프로젝트

일부 코드와 방식은 [exelban/stats](https://github.com/exelban/stats),
[vladkens/macmon](https://github.com/vladkens/macmon), [MonitorControl](https://github.com/MonitorControl/MonitorControl),
[DockAnchor](https://github.com/bwya77/DockAnchor), [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)에서
가져왔습니다. 터치 프로토콜 정보는 커뮤니티의 XENEON EDGE 드라이버 프로젝트들을 참고했습니다. 터미널
글꼴은 [Nerd Fonts](https://github.com/ryanoasis/nerd-fonts) 아이콘이 추가된
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono)이고, 대시보드 글꼴은
[Pretendard](https://github.com/orioncactus/pretendard)입니다.
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 정리되어 있습니다.

## 피드백

버그나 제안은 [Issues](../../issues)에 남겨 주십시오. macOS 버전과 설정 → 진단의 로그를 함께 적어
주시면 원인을 찾기 쉽습니다. 유용하게 쓰셨다면 Star를 눌러 주십시오. 다른 XENEON EDGE 사용자가
프로젝트를 찾는 데 도움이 됩니다.

## 면책 조항

이 소프트웨어는 어떠한 보증 없이 있는 그대로 제공됩니다. DDC/CI로 디스플레이 설정을 쓰고, 터치
컨트롤러를 점유하고, 입력 이벤트를 만들어 보내고, macOS 비공개 API를 사용합니다. 사용에 따른
책임은 사용자에게 있으며, 사용으로 인해 발생하는 손상, 데이터 손실, 하드웨어 문제를 포함한 모든
문제에 대해 개발자는 책임을 지지 않습니다.

## 라이선스

[MIT](LICENSE). CORSAIR와 XENEON은 해당 소유자의 상표이며, 하드웨어 이름을 표기하는 용도로만
사용했습니다.
