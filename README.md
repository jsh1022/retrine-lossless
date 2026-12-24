<p align="right"><b>한국어</b> · <a href="README.en.md">English</a></p>

<p align="center">
  <img src="docs/icon.png" width="128" alt="Retrine 앱 아이콘">
</p>

<h1 align="center">Retrine</h1>

<p align="center">
  <strong>iOS용 Spotify에 Liquid Glass 플레이어, 싱크 가사, Metal 셰이더를 더합니다.</strong><br>
  직접 준비한 Spotify IPA를 빌드하고 서명해 탈옥 없이 사용하세요.
</p>

<p align="center">
  <a href="https://github.com/oneulddu/Retrine/releases"><img src="https://img.shields.io/github/v/release/oneulddu/Retrine?label=Release&amp;color=1F6FEB" alt="GitHub Release"></a>
  <img src="https://img.shields.io/badge/Spotify-9.1.90%20%7C%209.2.0%20%7C%209.2.2%20%7C%209.2.4%20%7C%209.2.6%20%7C%209.2.10-16834B" alt="Spotify 9.1.90 | 9.2.0 | 9.2.2 | 9.2.4 | 9.2.6 | 9.2.10">
  <img src="https://img.shields.io/badge/Redesign-iOS%2026%2B-4B5363" alt="Redesign · iOS 26+">
  <img src="https://img.shields.io/badge/Native-iOS%2016.1%2B-4B5363" alt="Native · iOS 16.1+">
  <a href="#지원-언어"><img src="https://img.shields.io/badge/Languages-8-526A86" alt="8 Languages"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-526A86" alt="GPL-3.0"></a>
  <a href="https://github.com/oneulddu/Retrine/issues"><img src="https://img.shields.io/github/issues/oneulddu/Retrine?label=Issues&amp;color=6E7781" alt="GitHub Issues"></a>
</p>

<p align="center">
  <a href="#화면-미리보기">미리보기</a> ·
  <a href="#주요-기능">주요 기능</a> ·
  <a href="#두-가지-화면">화면 비교</a> ·
  <a href="#플레이어와-가사">플레이어와 가사</a> ·
  <a href="#직접-빌드하기">빌드</a> ·
  <a href="#서명과-번들-id">서명</a> ·
  <a href="#업데이트와-문제-해결">문제 해결</a> ·
  <a href="AGENTS.md">개발 안내</a> ·
  <a href="https://github.com/oneulddu/Retrine/issues/new/choose">버그 제보</a>
</p>

> [!NOTE]
> Retrine은 [Vitrine](https://github.com/My-Name-Is-Jeff/vitrine)에서 갈라져 나온 오픈소스 Theos 트윅(Objective-C + Logos)입니다. **완성된 IPA와 `.deb`는 배포하지 않습니다.** 지원 버전의 복호화된 Spotify IPA를 직접 준비해 GitHub Actions나 Mac/Linux에서 빌드하세요.

## 화면 미리보기

<table align="center">
  <tr>
    <td align="center"><a href="docs/screenshots/now-playing.webp"><img src="docs/screenshots/now-playing.webp" width="192" alt="전체 화면 가사"></a><br><sub>전체 화면 가사</sub></td>
    <td align="center"><a href="docs/screenshots/album.webp"><img src="docs/screenshots/album.webp" width="192" alt="앨범"></a><br><sub>앨범</sub></td>
    <td align="center"><a href="docs/screenshots/playlist.webp"><img src="docs/screenshots/playlist.webp" width="192" alt="플레이리스트"></a><br><sub>플레이리스트</sub></td>
  </tr>
  <tr>
    <td align="center"><a href="docs/screenshots/queue.webp"><img src="docs/screenshots/queue.webp" width="192" alt="재생 대기열"></a><br><sub>재생 대기열</sub></td>
    <td align="center"><a href="docs/screenshots/live-activity.webp"><img src="docs/screenshots/live-activity.webp" width="192" alt="잠금 화면의 Live Activity"></a><br><sub>잠금 화면의 Live Activity</sub></td>
    <td align="center"><a href="docs/screenshots/home.webp"><img src="docs/screenshots/home.webp" width="192" alt="홈"></a><br><sub>홈</sub></td>
  </tr>
</table>

## 주요 기능

| 영역 | 핵심 기능 |
|---|---|
| **재설계 Liquid Glass UI** | iOS 26 이상에서 글래스 탭 바·검색창·미니 플레이어, 간결한 홈·앨범·보관함, iPad 분할 화면, 48가지 대체 앱 아이콘을 제공합니다. iOS 16.1 이상에서는 Spotify 기본 화면용 트윅을 쓸 수 있습니다. |
| **플레이어 배경 · Metal 셰이더** | Still, Colors, Fluid(GPU Smooth 지원), 움직이는 아트워크(Canvas · Apple Music 커버), 오디오·가사 반응형 비주얼라이저 7종, Pure Black, 사용자 사진, 그리고 Clover 기반 커스텀 Metal/WGSL 셰이더를 지원합니다. |
| **싱크 가사 · 노래방 · 번역 · PiP** | 17개 가사 소스(단어·줄 단위 싱크 지원, Genius 일반 가사 포함), 오프라인 가사 저장, 기기 내 보컬 감소(노래방), 발음 표기(라틴·한글·일본어), 온디바이스/AI 번역과 문화적 해설, 다른 앱 위에 띄우는 화면 속 화면(PiP) 가사를 지원합니다. |
| **잠금 화면 · Live Activity** | iOS 26 이상에서 움직이는 아트워크와 전체 화면 가사(6가지 레이아웃, 원본 위젯 커버 유지 옵션)를 표시합니다. iOS 17 이상에서는 잠금 화면과 Dynamic Island용 Live Activity를 제공합니다. |
| **커버 · 로컬 라이브러리 · FLAC** | 앨범의 다른 Apple Music 애니메이션 에디션이나 사진 앱의 이미지·영상으로 커스텀 커버를 지정하고, 로컬 오디오 가져오기와 로컬 FLAC/ALAC 스트림 대체 재생, `⋯` 메뉴 커스터마이징, Safari **Retrine에서 열기** 확장을 쓸 수 있습니다. |
| **오디오 엔진 · 제스처 · 햅틱** | 그래픽 EQ, AutoEq, Convolver, 리버브, 크로스피드, Liveprog(EEL2), 속도·피치, Automix·크로스페이드 통합 설정, 더블 탭 영역, AirPods 머리 제스처, 백그라운드 iOS 음악 햅틱을 제공합니다. |
| **개인정보 보호 · 투명한 빌드** | 감상 통계와 API 키는 기기에만 보관합니다. 텔레메트리 차단, 공유 링크 추적 정보 제거, 광고·업셀 숨기기, 선택형 앱 로컬 WireGuard/프록시와 실험적 Pixie 네이티브 다운로드를 지원합니다. |
| **8개 언어 기본 지원** | 한국어, English, Español, Tiếng Việt, Русский, 简体中文, Čeština, Українська를 앱 UI·설정·Safari 확장에 걸쳐 모두 지원합니다. |

## 두 가지 화면

**모드 설정 → 재설계 UI**에서 화면을 고르고 Spotify를 다시 엽니다. 모드 설정은 탭 바의 **홈을 길게 누르거나**, 사이드 메뉴 첫 줄 또는 Spotify 설정 맨 아래에서 열 수 있습니다.

| | 재설계 화면 | Spotify 기본 화면 |
|---|---|---|
| 지원 환경 | iOS 26 이상 · Liquid Glass | iOS 16.1 이상 · Spotify 기본 화면 |
| 탐색 | 글래스 탭 바·검색창·재생 바, 탭 분리(Split Tabs) | 화면 요소 숨기기, 글래스 헤더 버튼 |
| 화면 구성 | 간결한 홈, 색을 입힌 글래스 검색 카테고리, 큰 제목 하나로 정리한 보관함(컴팩트 보관함 모드 지원). 앨범·플레이리스트·아티스트 페이지에는 시스템 메뉴를 여는 `⋯` 버튼이 고정됩니다. | 홈 그라데이션, AMOLED 모드와 강조 색상을 각각 선택할 수 있습니다. |
| 플레이어 | Apple Music 스타일 가사, 선택 가능한 Apple Music 대기열, 검은 바탕에 Spotify·Apple Music·사용자 지정 강조 색상 | Spotify의 플레이어와 탐색 방식을 유지합니다. |

재설계 화면에서는 기본 화면용 트윅이 꺼집니다. 광고·개인정보 보호, 가사 소스, 제스처, 차단 목록, 진동, 속도·피치, Live Activity는 두 화면에서 함께 쓸 수 있습니다.

설정 검색으로 원하는 항목을 바로 찾을 수 있으며, **모양 및 탐색**, **화면**, **오디오 및 재생**, **Spotify 외부 및 기기**, **개인정보 보호, 네트워크 및 다운로드**, **고급 및 정보**의 여섯 구역으로 정리되어 있습니다.

**앱 아이콘**은 **화면 모양 → 앱 아이콘**에서 48가지 중 고를 수 있습니다. 자세한 목록과 제작 방식은 [icons/README.md](icons/README.md)를 참고하세요.

<p align="center">
  <img src="icons/Retrine.png" width="56" alt="Retrine">
  <img src="icons/Retrine_Glacier.png" width="56" alt="Retrine Glacier">
  <img src="icons/Retrine_Emerald.png" width="56" alt="Retrine Emerald">
  <img src="icons/Retrine_Ember.png" width="56" alt="Retrine Ember">
  <img src="icons/Retrine_Twilight.png" width="56" alt="Retrine Twilight">
  <img src="icons/Retrine_Smoke.png" width="56" alt="Retrine Smoke">
  <img src="icons/Retrine_Crimson.png" width="56" alt="Retrine Crimson">
  <img src="icons/20th_Anniversary.png" width="56" alt="20th Anniversary">
</p>

## 플레이어와 가사

재설계 플레이어에서는 앨범 커버와 가사, 대기열을 한 화면에서 오갈 수 있습니다. 가사 화면에는 항상 Apple Music 스타일이 적용되며, 글자 크기·줄 간격·블러·글로우·웨이브를 프리셋과 실시간 미리보기로 조정할 수 있습니다.

### 플레이어 배경과 Metal 셰이더

| 플레이어 배경 | 화면에 보이는 것 |
|---|---|
| **Still · Colors** | Still은 흐린 앨범 커버를 고정하고, Colors는 커버에서 뽑은 색을 천천히 움직입니다. |
| **Fluid** | 커버가 흐르듯 움직이다가 일시 정지하면 멈춥니다. 지원 기기에서는 GPU로 그리는 Smooth 스타일을 선택할 수 있습니다. |
| **Animated** | 곡의 Spotify Canvas나 앨범의 Apple Music 움직이는 커버를 보여 줍니다. 클립이 없는 곡은 Fluid 위의 커버, 전체 화면 커버, Visualizer 중에서 고릅니다. |
| **Visualizer** | Hills·Bars·Nebula·Halo는 오디오에 반응하고, Lyrics·Poster·Cut은 싱크 가사에 맞춰 움직입니다. |
| **Pure Black · Your Photo** | 순수 검은 배경이나 직접 고른 사진을 씁니다. 사진은 가사가 잘 읽히도록 어둡게 표시됩니다. |
| **Metal 셰이더 (Clover)** | 기본 팩 외에 WGSL 드래프트 ZIP, Workshop JSON, Metal 소스를 가져와 기기에서 컴파일할 수 있습니다. 플레이어·가사 효과는 자동·배터리 절약·균형·고화질 모드를 지원하며 저전력 모드나 과열 시 멈춥니다. 잠금 화면에서는 6초 반복 영상이나 동기화 가사 카드를 선택할 수 있습니다. 기본 디자인은 요청 시에만 카드를 그리며, 파일별로 WebKit 원본 디자인을 선택할 수 있습니다. |

### 대기열, 탐색과 iPad

- **Apple Music 스타일 대기열.** iPhone의 기본 대기열은 Spotify 방식입니다. **모드 설정 → 플레이어 → 대기열**에서 **Apple Music**을 고르고 Spotify를 다시 시작하면 플레이어 안에서 셔플·반복·수면 타이머·AutoMix를 조작하고 곡 옆 손잡이를 끌어 순서를 바꿀 수 있습니다.
- **DJ 대기열과 재생 기억.** 두 화면 모두 **DJ 대기열**을 켜고 재시작하면 Spotify 대기열에서 DJ가 틀 다음 곡을 보거나 순서를 바꾸고 뺄 수 있으며, **다음 DJ 세트** 버튼으로 다음 구간으로 넘어가거나 새 믹스를 요청할 수 있습니다. **재생 속도와 음높이 기억**을 켜면 앱을 다시 열어도 마지막 값이 유지됩니다.
- **플레이어·화면 세부 동작.** 재설계 화면에서 **음악 앱 아이콘**을 쓰면 현재 출력 기기가 표시되고 버튼에 강조 색상을 입힐 수 있습니다. 검색 설정에서 **Spotify 코드**를 켜면 헤더에서 코드를 스캔할 수 있고, 내 라이브러리의 `+`를 누르면 만들기 메뉴가 열립니다. 금요일에는 홈 헤더 오른쪽 버튼 테두리가 New Music Friday 배너나 카드 커버 색상을 따르고, 둘 다 없으면 분홍·보라색으로 표시됩니다.
- **최근 재생 목록.** 같은 플레이어 설정에서 최근 재생 목록을 표시하거나 숨길 수 있습니다. 대기열의 **지우기**는 화면에 표시된 항목만 숨기며, Spotify 계정의 청취 기록은 건드리지 않습니다.
- **iPad 레이아웃.** 가로 폭이 넉넉한 화면에서는 가로·세로 방향 모두 커버와 컨트롤이 한쪽에, 가사나 대기열이 다른 쪽에 배치됩니다. 캡슐형 미니 플레이어에는 커버·제목·재생 버튼 옆에 셔플·반복·가사·대기열 버튼이 놓입니다.

### 가사, 노래방, 번역과 화면 속 화면(PiP)

- **멀티 소스 싱크 가사:** 가사 소스를 순서대로 또는 동시에 조회합니다. 단어 단위 타이밍을 지원하는 소스에서는 음절·단어별로 따라갈 수 있고, 재설계 플레이어의 `⋯` 메뉴에서 현재 곡의 소스를 바꾸거나 LRCLIB·ALSong에서 직접 검색해 고정할 수 있습니다. 가로 모드 가사와 가사 카드 공유도 지원합니다.
- **오프라인 저장:** 가사를 기기에 저장해 오프라인에서 읽고, 직접 준비한 LRC·TTML·XML·TXT 파일을 가져오거나 붙여넣을 수 있습니다. Pixie를 쓰면 다운로드한 곡의 가사도 자동으로 저장할 수 있습니다.
- **발음 표기와 번역:** 발음은 라틴 문자·한글로, 일본어는 로마자·히라가나로 오프라인 표시할 수 있으며 언어별 표시 규칙을 저장해 둘 수 있습니다. 번역은 온디바이스 **Apple 번역**, **Apple Intelligence**, **Google 번역**, **Bing 번역**, **DeepL**, 그리고 본인 API 키를 쓰는 **Gemini**, **Claude**, **OpenAI 호환 서비스**(AI 발음 표기·문화적 해설·사용자 프롬프트·앨범/플레이리스트 일괄 번역·저장된 번역의 JSON/ZIP 내보내기·가져오기 포함)를 지원합니다. API 키는 기기 키체인에만 보관합니다.
- **노래방 모드(Sing):** 기기 내 보컬 감소 모델(Mel-Band RoFormer)로 보컬을 줄이며, 최대 96 kHz Spotify 출력을 지원합니다.
- **화면 속 화면(PiP) 가사:** **모드 설정 → 화면 속 화면**을 켜면 다른 앱 위에 싱크 가사(발음·번역 포함)를 띄울 수 있으며, 가로·세로 배치와 텍스트 크기를 미리 보면서 조정할 수 있습니다.

<details>
<summary>지원하는 가사 소스 (17종)</summary>

가져온 가사(LRC·TTML·XML·TXT), BiniLyrics, Open Lyrics, LyricsPlus, Musixmatch, Unison, NetEase, LRCLIB, Bugs, Genie, ALSong, PetitLyrics, Spicy Lyrics, QQ Music, KuGou, Deezer, Genius.

</details>

### 잠금 화면과 Live Activity

- **잠금 화면 전체 화면 아트워크 (iOS 26 이상):** Spotify Canvas나 Apple Music 움직이는 커버, 전체 화면 가사, 또는 둘을 함께 표시할 수 있습니다. 가사 레이아웃(가운데, 왼쪽, 메시지, 아트워크 위, 포스터, 바이닐), **원본 위젯 커버 유지**, 위젯 별 버튼으로 움직이는 아트워크와 가사를 전환하는 옵션을 제공합니다.
- **잠금 화면 한 줄 가사:** iOS 26 미만에서도 잠금 화면에 현재 가사 한 줄을 표시할 수 있습니다.
- **Live Activity (iOS 17 이상):** 잠금 화면과 Dynamic Island에 현재 가사, 다음 곡 목록, 또는 재생·대기열·수면 타이머 컨트롤을 표시합니다.

### 커스텀 커버, 로컬 라이브러리와 공통 기능

| 기능 | 할 수 있는 일 |
|---|---|
| **커버와 보관함 도구** | 앨범 페이지에서 다른 Apple Music 애니메이션 에디션을 고르거나 사진 앱의 이미지·영상을 커스텀 커버로 지정할 수 있습니다. 앨범 설명, 재생 횟수 표시, 곡·앨범·플레이리스트 `⋯` 메뉴 숨기기·순서 변경, 좋아요한 곡 다중 선택을 지원합니다. |
| **로컬 음악과 무손실 FLAC** | 파일 앱에서 오디오 파일을 가져와 Spotify 로컬 파일로 관리하고 아티스트·앨범·폴더별로 탐색할 수 있습니다. `파일 › Spotify › Lossless`에 FLAC/ALAC 파일을 넣어 두면 곡이 일치할 때 Spotify 스트림 대신 로컬 무손실 오디오로 재생할 수 있습니다. |
| **오디오 효과와 재생** | 그래픽 EQ와 공유 가능한 프리셋, AutoEq 헤드폰 보정, Convolver(IR), 리버브, 크로스피드, Liveprog(EEL2 스크립트), 속도·피치를 조절하고, Spotify의 Automix와 크로스페이드를 한 페이지에서 설정합니다. |
| **제스처와 진동** | 플레이어의 더블 탭 영역, AirPods 머리 제스처, 컨트롤 햅틱과 백그라운드에서도 동작하는 iOS 음악 햅틱을 지원합니다. |
| **차단과 개인정보 보호** | 차단한 곡·아티스트를 건너뜁니다. 팟캐스트용 SponsorBlock은 기본으로 꺼져 있습니다. 감상 통계는 기기에만 저장하며, 텔레메트리를 차단하고 공유 링크에서 추적 정보를 지울 수 있습니다. |
| **광고와 Premium 상태** | 첫 실행의 **광고 없음**으로 광고 숨기기·업셀 숨기기·Premium 위장을 함께 켭니다. 업셀 숨기기는 앱 내 Premium 가입 권유도 거르며, Premium 위장은 DJ, SongDNA 카드, 뮤직 비디오 옵션과 앨범 페이지의 **대기열에 추가**를 활성화합니다. |
| **네트워크** | Spotify 앱 안에서 WireGuard나 프록시를 사용할 수 있습니다. 직접 설정한 뒤 켜야 합니다. [적용 범위와 한계](#wireguard와-프록시) |

## 지원 언어

Retrine의 UI, 모드 설정, **Retrine에서 열기** Safari 확장 프로그램은 아래 8개 언어를 기본 지원합니다.

`한국어` · `English` · `Español` · `Tiếng Việt` · `Русский` · `简体中文` · `Čeština` · `Українська`

## 요구 사항

| 항목 | 지원 범위 |
|---|---|
| **Spotify** | **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6**(배포 및 Pixie 기준 버전), **9.2.10**(실험적 호환 버전)의 복호화된 IPA를 지원합니다. 다른 버전에서도 빌드 시 IPA를 검사해 Pixie와 WireGuard를 자동으로 맞추며, 검증을 통과하지 못하면 빌드를 중단합니다. 지원 목록에 없는 버전에서는 경고를 표시하지만 앱 실행을 막지는 않습니다. |
| **재설계 화면 · 잠금 화면 전체 화면 아트워크** | **iOS 26 이상** |
| **Spotify 기본 화면** | iOS 16.1 이상 |
| **Live Activity** | iOS 17 이상 |
| **WireGuard / 프록시** | 빌드 시 전송 검사를 통과한 Spotify IPA. 프록시 라우팅은 iOS 17 이상 |

Retrine은 버전마다 바뀌는 Spotify 내부 클래스를 후킹하므로, 목록 밖의 버전은 빌드가 되더라도 일부 동작이 깨질 수 있습니다. 재설계 화면은 iOS 26부터 제공되는 `UIGlassEffect`를 사용합니다. 그보다 낮은 버전에서는 테스트되지 않았다는 경고를 확인해야만 재설계 UI를 켤 수 있으며, 재설계 화면으로 실행하다 멈추면 다음 실행 시 Spotify 기본 화면으로 자동 복귀해 나머지 기능을 그대로 유지합니다.

## 직접 빌드하기

지원 버전의 복호화된 Spotify IPA가 필요합니다. Spotify 9.2.6을 기본 설정으로 빌드하면 `retrine-<version>-pixie.ipa`가 생성되며, 이를 SideStore, Feather 등 원하는 서명 도구로 서명해 설치합니다.

릴리스에는 `.deb`도 포함하지 않습니다. 트윅만 수동으로 주입하면 재설계 화면에 필요한 앱 패치(글래스 탭 바), Live Activity, 백그라운드 음악 햅틱, Connect 로컬 기기 검색이 빠지기 때문입니다. 반드시 IPA로 빌드하세요.

### GitHub Actions로 빌드 (Mac 불필요)

1. 이 저장소를 포크하고, 포크한 저장소의 **Actions** 탭에서 워크플로를 활성화합니다.
2. 포크의 **Actions → Build IPA from your own Spotify IPA → Run workflow**를 선택합니다.
3. 아래 입력값을 채우고 실행합니다.
4. 기본값을 사용했다면 완료된 실행의 **Artifacts → retrine.ipa**를 받아 압축을 풉니다. `filebin`을 골랐다면 실행 요약의 다운로드 링크를 엽니다.

| 입력값 | 기본값 | 설명 |
|---|---|---|
| Decrypted Spotify IPA URL | (필수) | 복호화된 IPA의 직접 다운로드 링크(Dropbox 및 Google Drive 공유 링크 지원). 링크는 로그에서 자동으로 가려집니다. |
| Where to put the result | `artifacts` | `artifacts`, `filebin`, `both` 중 선택. `filebin`을 고르면 실행 요약에 filebin.net 링크가 표시되며, 며칠 동안 사용하지 않으면 삭제됩니다. |
| Remove every app extension (PlugIns/) | 꺼짐 | IPA에서 앱 확장을 모두 제거합니다. [서명과 번들 ID](#서명과-번들-id)를 참고하세요. |
| Include app-local WireGuard / proxy | 켜짐 | 라우팅 요구 사항과 한계는 [WireGuard와 프록시](#wireguard와-프록시)를 참고하세요. |
| Include Pixie native downloads | 켜짐 | 프로필이 없는 Spotify 빌드는 IPA에서 패치 위치를 자동으로 찾으며, 찾지 못하면 빌드가 실패합니다. |
| Bundle ID | `app.retrine.player` | 서명할 App ID와 같아야 하며, 앱 확장 ID도 이를 따라갑니다. Spotify ID를 유지하려면 `com.spotify.client`를 직접 입력합니다. |
| macOS runner | `macos-latest` | `macos-latest`(Apple Silicon)와 `macos-26-intel`(Intel) 모두 Xcode 26.6을 사용합니다. 30초 안에 러너가 배정되지 않으면 같은 커밋으로 다른 러너에서 다시 시도하며, 최대 다섯 번 전환한 뒤 마지막 러너를 기다립니다. |

내려받은 파일은 빌드 전에 검증하므로, HTML 로그인 페이지나 중간에 끊긴 파일이면 즉시 실패합니다.

## retrine-lossless 커스텀 빌드

이 브랜치는 Retrine 1.0.4 정식에 무손실 소스·재생 진단, 다음 곡 한 곡만 사전 준비, 유선 출력, 최근 재생 25곡 다시 듣기, 앨범·플레이리스트 재생 수와 제목 옵션을 적용합니다.
Clover는 별도 컴패니언 없이 내장됩니다. 잠금 화면 출력은 960×1280이며, 네이티브 가사 카드는 화면 전체 확대 없이 가사만 갱신합니다. 움직이는 아트워크가 있으면 정지 전체 화면 커버 설정보다 우선합니다. 전체 가사를 열면 플레이어 셰이더 배경을 흐리되 가사·조작부와 전용 가사 셰이더는 그대로 둡니다.

Spotify 9.2.6 IPA를 쓰는 Mac 소스 빌드: `make release CLOVER=1 IPA="$HOME/Downloads/Spotify-9.2.6.ipa"`. 공식 Retrine의 사전 빌드 키트에는 이 브랜치의 수정점이 없으므로 사용하지 마세요.

<details>
<summary><b>Mac 및 Linux(사전 빌드 키트)에서 빌드</b></summary>

<br>

#### Mac에서 소스 빌드

Theos를 `~/theos`에 설치하고, iPhoneOS 26 이상 SDK가 있는 Xcode를 `xcode-select`로 선택합니다. `~/theos/sdks`의 SDK만 쓴다면 `PIXIE=0`으로 빌드해야 하며, Live Activity와 Open in Retrine 확장도 빠집니다.

```sh
brew install make ldid zsign libimobiledevice
uv tool install "cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw"
```

- **WireGuard:** 기본 IPA 빌드에 포함되며, `WireGuard/go.mod`에 고정된 Go 버전이 정확히 필요합니다. `WIREGUARD=0`으로 빌드하면 제외되며 Go도 필요 없습니다.
- **Clover 셰이더:** 기본 빌드에 포함되는 셰이더는 [SpyGdev/Clover](https://github.com/SpyGdev/Clover/tree/c259ed9d9b3ccd7a41011f5e074bc5ec5693838c)(GPL-3.0)를 기반으로 합니다. 소스 빌드에는 Rust, Cargo와 `aarch64-apple-ios` 타깃이 필요하며, `CLOVER=0`으로 빌드하면 Clover와 Rust 없이 빌드할 수 있습니다. 사전 빌드 키트에는 Clover가 포함됩니다.

복호화된 `.ipa`를 `ipa/`에 넣고(`Spotify-9.2.6.ipa`가 있으면 우선 사용하며, 다른 파일은 `IPA=`로 지정) 아래 명령을 실행합니다.

```sh
make release                 # 9.2.6: out/retrine-<version>-pixie.ipa
make release PIXIE=0         # Pixie 제외: out/retrine-<version>.ipa
make release NO_PLUGINS=1    # 앱 확장 모두 제거
make install                 # 빌드 후 본인 인증서로 서명해 기기에 설치
```

Mac에서 `make release`로 만든 IPA는 번들 ID를 따로 지정하지 않으면 Spotify의 `com.spotify.client`를 유지합니다. 바꾸려면 환경 변수로 지정하세요: `BUNDLE_ID=<본인 App ID> make release` (GitHub Actions 기본값은 `BUNDLE_ID=app.retrine.player`입니다.)

`make install`은 `.signing.env`에서 `SIGN_P12`, `SIGN_PROFILE`, `SIGN_P12_PASSWORD`를 읽습니다. `.signing.env.example`을 복사해 채워 넣으세요. 첫 빌드는 IPA에서 Spotify 플래그를 읽느라 약 1분 걸리며, `make flags`로 다시 생성할 수 있습니다.

#### Linux에서 사전 빌드 키트로 조립

Linux에서는 컴파일 없이 릴리스에 첨부된 `retrine-prebuilt-kit.tar.gz`와 `retrine-prebuilt-kit.tar.gz.sha256`을 같은 폴더에 받아 조립할 수 있습니다(체크아웃한 소스가 해당 릴리스 태그와 일치해야 합니다). `python3`, `unzip`, `ldid`(`bash scripts/install-ldid.sh <폴더>`), `cyan`이 필요하며, arm64 Linux에서는 `cyan` 환경에 `lief`도 설치하세요. GitHub Actions 빌드도 같은 방식으로 Linux에서 먼저 조립하고, 키트가 맞지 않을 때만 macOS에서 컴파일합니다.

```sh
python3 -B scripts/prebuilt_kit.py verify-extract retrine-prebuilt-kit.tar.gz --out kit --check-inputs
make release PREBUILT=kit
```

#### Safari 확장 프로그램 (Retrine에서 열기)

**설정 > Safari > 확장 프로그램**에서 **Retrine에서 열기**를 켜고 `open.spotify.com`, `spotify.link`, `spotify.app.link`에서 허용하세요. 곡, 앨범, 아티스트, 플레이리스트, 팟캐스트 또는 에피소드 페이지를 직접 열면 확장이 해당 항목을 Retrine에서 한 번 열어 봅니다. Safari에 그대로 있으면 오른쪽 아래의 **Retrine에서 열기** 버튼을 누르세요. 프로필(`user`), 임베드(`embed`), Jam 초대(`socialsession`) 페이지에서는 버튼으로만 엽니다.

Safari 주소가 `spotify.link`나 `spotify.app.link`로 남아 있으면 버튼을 누르세요. 확장이 실행되기 전에 단축 링크가 미디어 페이지로 연결되면 해당 페이지를 직접 열었을 때와 같이 동작합니다. 확장에는 별도 App ID가 필요하므로 `NO_PLUGINS=1`로 빌드하거나 무료 계정 서명 도구가 확장을 제거하면 사용할 수 없습니다.

#### Apple Watch 앱 유지 (실험적)

`scripts/pipeline.sh <ipa> --no-flex --keep-watch`를 쓰면 Spotify의 Apple Watch 앱을 남깁니다(**테스트되지 않음**). iPhone에서 복호화하면 arm64 빌드만 살아남기 때문에 Apple Watch Series 9, Ultra 2 이후 모델에서만 실행할 수 있고, Watch 앱 ID를 본인 App ID에 맞게 바꾸고 Watch용 별도 프로필로 서명해 주는 서명 도구가 필요합니다. `make install`은 아직 이를 지원하지 않습니다.

</details>

## 서명과 번들 ID

| 번들 ID | 설치 결과 |
|---|---|
| `app.retrine.player` · GitHub Actions 기본값 | 정식 Spotify와 나란히 설치됩니다. 예전 기본값으로 설치한 앱의 로그인·설정·다운로드는 새 앱으로 넘어오지 않습니다. |
| `com.spotify.client` · Mac `make release` 기본값 | 최종 서명 ID가 `com.spotify.client`이면 정식 Spotify를 대체합니다. 예전 기본값으로 설치한 Retrine을 업데이트할 때도 이 ID로 서명하세요. |

Mac에서 `make install`을 실행하면 프로비저닝 프로필에 명시된 App ID로 다시 서명합니다. 와일드카드 프로필이면 IPA의 번들 ID를 유지합니다.

**번들 ID를 서명 인증서의 App ID와 일치시키세요.** 앱 확장 ID도 이를 따라갑니다. ID가 달라도 앱은 실행되지만 잠금 화면 플레이어를 눌러 앱을 열 수 없습니다. 첫 실행 안내에서 필요한 ID를 확인할 수 있습니다.

<details>
<summary>서명 도구와 무료 Apple ID 안내</summary>

- Feather에서는 App ID를 **Identifier**에 넣고 **PPQ protection**을 끕니다. AltStore, SideStore, Sideloadly는 자동으로 처리합니다.
- 무료 Apple ID 서명은 **7일** 동안 유효합니다. 모드 설정에서 만료일을 확인할 수 있습니다.
- 무료 계정은 등록할 수 있는 App ID 수가 제한되고 확장마다 ID가 하나씩 필요하므로, 대개 **Remove every app extension**을 켜야 합니다. 이 경우 Live Activity, Open in Retrine 공유 동작, Spotify 위젯·Siri·알림 확장도 함께 빠집니다.
- 무료 계정으로 `com.spotify.client`에 서명하면 해당 ID가 본인 Apple 계정에 등록됩니다. 일부 무료 계정에서 서명이 막혔다는 제보가 늘어 GitHub Actions 기본값을 변경했으며, 정확한 원인은 확인되지 않았습니다.

</details>

## WireGuard와 프록시

> [!WARNING]
> 이 기능은 **누출을 완전히 막아 주는 VPN도, 기기 전체에 적용되는 VPN도 아닙니다.** 검토된 Spotify 경로만 터널이나 프록시로 보내고, 그럴 수 없을 때는 보호 대상 경로를 차단합니다. 보안 경계로 여기지 마세요.

- 빌드에 기본 포함되지만 `.conf`를 가져오거나 프록시를 저장하고, 직접 켠 뒤 Spotify를 다시 시작하기 전까지는 꺼져 있습니다.
- 적용되지 않는 경로: 백그라운드 세션, 웹 로그인, `AVURLAsset`, 트윅 초기화 전 트래픽, 로컬 네트워크 예외, 다른 Connect 기기에서의 재생.
- WireGuard는 IPA 빌드 시 검사한 Spotify 실행 파일과 현재 실행 중인 파일이 일치할 때만 네트워크 훅을 활성화합니다. 실기기에서 확인하지 않은 버전에서는 일부 트래픽이 터널 밖으로 나갈 수 있습니다.
- WireGuard 없이 빌드(`WIREGUARD=0`)하면 이전에 켜 두었더라도 라우팅과 차단이 전혀 적용되지 않습니다.

전체 설계와 적용 범위·한계: [docs/wireguard.md](docs/wireguard.md)

## Pixie 네이티브 다운로드 (실험적)

IPA에는 Pixie의 네이티브 다운로드 관리자가 기본으로 포함되며, 오프라인 백업과 가사 자동 저장 기능을 함께 지원합니다. Spotify **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6**, **9.2.10** 빌드는 저장소 프로필을 쓰고, 그 밖의 빌드는 빌드 시 IPA에서 패치 위치를 자동으로 찾아 검증합니다. 위치를 하나라도 증명하지 못하면 추측해서 패치하지 않고 빌드를 중단합니다. 제외하려면 `PIXIE=0`(파이프라인에서는 `--no-pixie`)을 지정하세요.

- **9.2.0 · 9.2.2:** 다운로드, 앱 재시작 후 유지, 삭제를 실기기에서 확인했습니다. 9.2.2에서는 앨범 다운로드, 오프라인 재생, M4A·Ogg 내보내기도 확인했습니다.
- **9.2.4 · 9.2.6:** 곡 다운로드와 9.2.6의 내보내기·오프라인 재생·재시작 유지를 실기기에서 확인했습니다.
- **9.2.10(실험적 호환):** 제한·예약 필드가 포인터로 바뀌어 프로필과 런타임 어댑터를 거기에 맞췄습니다. 실기기에서 다운로드와 비행기 모드 오프라인 재생을 확인했으며, 콜드 스타트 후 오프라인 재생과 내보내기는 아직 확인하지 않았습니다.
- 장기 오프라인 라이선스 갱신은 아직 검증되지 않았습니다.

지원 빌드와 세부 제한 사항: [docs/pixie.md](docs/pixie.md) (영문)

## 업데이트와 문제 해결

### 업데이트

**모드 설정 → 모드 → 업데이트**에서 이 저장소의 [GitHub Releases](https://github.com/oneulddu/Retrine/releases)를 확인해 현재 버전보다 새로운 모든 릴리스의 변경 내역을 볼 수 있습니다. 새 릴리스가 나오면 Spotify를 연 지 몇 초 뒤에 릴리스당 한 번 안내 시트가 표시됩니다. 베타는 **베타 포함**이 켜져 있을 때만 확인합니다(베타 빌드에서는 기본 켜짐).

릴리스에는 IPA가 첨부되지 않습니다. 업데이트하려면 포크를 동기화(**Sync fork**)한 뒤 워크플로를 다시 실행하거나, Mac에서 최신 코드를 받아 `make release`를 실행하세요.

### 자주 묻는 문제 해결

| 증상 | 확인 및 해결 방법 |
|---|---|
| 잠금 화면 플레이어를 눌러도 앱이 열리지 않음 | 서명 인증서의 App ID와 IPA의 **Bundle ID**가 일치하는지 확인하세요. Feather 사용 시 **PPQ protection**을 꺼야 합니다. |
| 무료 Apple ID에서 App ID 한도 오류 발생 | 빌드 시 **Remove every app extension**(`NO_PLUGINS=1`)을 켜서 확장을 제외하고 빌드하세요. |
| iOS 26 미만에서 재설계 화면이 멈춤 | 앱을 다시 열면 자동으로 Spotify 기본 화면으로 복귀하며, 나머지 기능은 그대로 유지됩니다. |
| 백그라운드에서 iOS 음악 햅틱이 멈춤 | `.deb` 수동 주입이 아니라 Retrine IPA 빌드로 설치해야 백그라운드 권한이 포함됩니다. |
| WireGuard/프록시 활성화 후 연결이 차단됨 | 복구 안내에서 **앱 내 VPN 끄기**를 선택하고 Spotify를 다시 시작하세요. |

### 버그 제보와 기능 제안

[Issues](https://github.com/oneulddu/Retrine/issues/new/choose)에서 **Bug report** 또는 **Feature request** 템플릿을 골라 작성해 주세요. 모드와 Spotify 버전은 **모드 설정 → 모드**에서 확인할 수 있으며, 같은 페이지의 **설정 내보내기** 파일을 첨부하면 특정 설정에서만 발생하는 문제를 훨씬 빠르게 찾을 수 있습니다.

## 개발자용 문서

- [AGENTS.md](AGENTS.md): 소스 레이어, 검사 및 빌드 명령
- [docs/tweaks.md](docs/tweaks.md): 소스 아키텍처 및 `tweak/Sources/` 모듈 맵
- [CHANGELOG.md](CHANGELOG.md): 버전별 전체 변경 내역
- [docs/wireguard.md](docs/wireguard.md): WireGuard / 프록시 설계와 검증
- [docs/pixie.md](docs/pixie.md): Pixie 네이티브 다운로드 타깃과 제한 사항
- [icons/README.md](icons/README.md): 대체 앱 아이콘 목록과 생성 방법

## 크레딧

Retrine의 기반인 [Vitrine](https://github.com/My-Name-Is-Jeff/vitrine)은 Vojtěch Škopek의 [spoti.pw](https://github.com/skopevoj/spoti.pw)에서 갈라져 나왔습니다. 출발점은 GPL-3.0으로 공개된 마지막 버전인 0.21.1(커밋 `c790445`, 2026-09-23)입니다.

- 주입은 [cyan](https://github.com/asdfzxcvbn/pyzule-rw), 빌드는 [Theos](https://theos.dev)가 맡고, 화면 구조(view tree)는 [FLEX](https://github.com/FLEXTool/FLEX)(`vendor/`에 있는 hopeless의 AutoFLEX 빌드)로 살펴봅니다.
- 광고 차단, Premium 상태와 대체 앱 아이콘 일부는 [EeveeSpotify Reincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated)에서 가져왔습니다.
- Pixie 네이티브 다운로드는 [Glongq/Vitrine-Pixie](https://github.com/Glongq/Vitrine-Pixie)에서 가져왔습니다. 자세한 출처는 [docs/pixie.md](docs/pixie.md)를 참고하세요.
- Metal 셰이더 파이프라인과 잠금 화면 가사 카드는 [SpyGdev/Clover](https://github.com/SpyGdev/Clover/tree/c259ed9d9b3ccd7a41011f5e074bc5ec5693838c)(GPL-3.0)를 기반으로 합니다.
- 오디오 효과에 쓰인 서드파티 코드와 라이선스는 [vendor/audio/README.md](vendor/audio/README.md)에 정리되어 있으며, 노래방 보컬 분리는 Mel-Band RoFormer(MIT) 모델을 사용합니다.

## 라이선스

[GPL-3.0](LICENSE). Spotify와는 관련이 없습니다.
