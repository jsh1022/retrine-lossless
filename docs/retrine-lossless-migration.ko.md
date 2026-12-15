# Retrine Lossless: Vitrine 변경 이식 기록

## 기준과 범위

이 작업은 새 저장소 `/Users/sayongja/Documents/GitHub/retrine-lossless`의 `v1.0.1-beta.11` 태그를 기준으로
진행했습니다. 기존 `vitrine-clean` 저장소는 수정하지 않았습니다. 이 문서는 새 Retrine
저장소에 실제로 반영한 변경의 범위와 남은 실기기 확인 항목을 기록합니다.

주요 변경 파일은 다음과 같습니다.

- 앱 설정 연결: `tweak/Sources/App/Pages.{h,m}`, `ModSettings.x`, `tweak/Makefile` 및
  Retrine 번들의 영문·한국어 문자열.
- 음원 소스 및 인증: 새 `tweak/Sources/Shared/AudioSources/` 모듈, 관련 설정·재생 정보
  화면, `vendor/hosted-media/`의 호스팅 매체 지원 코드.
- 무손실 재생: `Shared/Lossless/Lossless.x`, `SGLosslessEngine.m`, 저장소·준비 PCM·이벤트
  코드와 새 segmented decode 및 유선 출력 지원 파일.
- 플레이어: `Redesigned/Player/PlayerQueue.m`, 설정·아트워크·모션 코드, `Shared/Player/AudioQuality.x`
  및 `SpeedPitch` 변경. Spotify 스타일 대기열에는 최근 기록 25곡과 재생 액션을 추가했습니다.

## 동작과 정책

- 음원 입력은 비암호화 스테레오 FLAC/ALAC 또는 무압축 PCM WAV/AIFF입니다. MP3, AAC,
  Atmos 및 DRM 스트림은 지원하지 않습니다. 진행 중 FLAC은 부분 디코딩 경로를 사용할 수
  있고, 실제 파일의 형식·샘플레이트·비트 깊이를 검사합니다.
<<<<<<< HEAD
- 다음 곡 사전 준비는 기본 켜짐이며 최대 세 곡을 대상으로 합니다. Wi-Fi에서는 바로 다음
  곡 전체와 그 다음 두 곡 각각 최대 2 MiB를 준비합니다. 모바일 데이터는 기본 차단이며,
  허용해도 바로 다음 곡 전체 준비는 별도 설정입니다. 재생 방식의 대기 시간 기본값은 10초입니다.
=======
- 다음 곡 사전 준비는 기본 켜짐이며 바로 다음 한 곡만 대상으로 합니다. Wi-Fi에서는 곡 전체를
  준비합니다. 모바일 데이터는 기본 차단이며, 허용해도 곡 전체 준비는 별도 설정입니다.
  재생 방식의 대기 시간 기본값은 10초입니다.
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
- 최고 음질 우선 동시 조회는 기본 꺼짐입니다. 켜면 후보를 병렬로 비교하되 최대 10초까지만
  기다립니다. 가능한 FLAC 후보는 부분 파일을 측정하고, 다른 형식은 기존 완성 파일 검사
  경로를 씁니다. 공급자 품질 표기만으로 우선순위를 정하지 않습니다.
- 내장 공급자의 만료 임박 인증은 만료까지 1시간 이하일 때 요청 중 갱신하는 정책을 유지합니다.
  만료된 활성 내장 소스는 앱 시작·복귀 시 순차 재인증을 시도합니다. 성공 알림은 생략하고
  실제 사용자 확인이 필요한 경우에만 인증 창을 표시합니다. 보안 검증을 우회하지 않습니다.
- Amazon Music은 네트워크 설정의 ‘Amazon Music만 WireGuard 사용’을 켜고 앱을 다시 열면 기존
  프로필로 웹 인증, 카탈로그 검색과 음원 다운로드를 연결합니다. 해당 모드에서 다른 소스는 직접
  연결합니다. Amazon은 서버가 제공하는 비암호화 무손실 파일만 사용할 수 있습니다.
- 재생 품질 팝오버는 최근 외부 PCM이 실제 출력 경로에 전달되었을 때만 해당 음원 품질로
  표시합니다. 단순히 파일이 준비되었거나 정렬되었다는 이유만으로 출력 품질을 단정하지 않습니다.
- Spotify 스트림은 Retrine의 기존 음질 등급(높은 음질·최고 음질 등)을 유지합니다. 음질 배경도
  유지하며, 실제 무손실 재생 글자에는 3초 주기의 강조 효과를 적용합니다.
- 플레이어 아트워크에는 정지 전체 화면 커버와 화면 아래까지 채우기 선택을 추가했습니다.
  정지 커버는 애니메이션 아트워크가 표시되지 않을 때 앨범 커버를 보여주고, 채우기는
  애니메이션 아트워크를 컨트롤 뒤까지 늘립니다.
- 대기열 기록은 Spotify 스타일에서만 확장하며 최대 25곡까지 표시·재생합니다. Apple Music
  스타일의 기존 10곡 기록, carry·복귀 동작은 유지합니다. Apple Music 스타일이 선택된 상태에서
  Spotify 목록으로 폴백한 경우에는 10곡과 읽기 전용 정책을 따릅니다.

## 빌드와 확인 상태

다음 호스트 검사는 통과했습니다.

- `harness/audio-sources/automatic-auth-check.sh`
- `harness/audio-sources/hosted-check.sh`
- `harness/audio-sources/source-race-check.sh`
- `harness/audio-sources/diagnostics-check.sh`
- `scripts/check-layers.sh tweak/Sources`
- `harness/queue-history/style-check.py` (Spotify/Apple Music 기록 격리)

`WIREGUARD=0` 설정의 프로젝트 컴파일도 통과했습니다. 이 기록에는 시뮬레이터, 기기,
IPA 설치 또는 실사용 재생 검증 결과가 없습니다. 특히 Spotify의 네이티브 queue controller를
확장하는 Swift ABI/reflection 경로가 실제 앱에서 올바르게 연결되는지는 런타임 확인 전입니다.
`SG_WIREGUARD=1` 어댑터와 설정 페이지의 엄격 문법 검사도 통과했습니다. 전체 WireGuard 엔진 빌드와 peer 연결은 확인하지 않았습니다.
무손실 handoff 하네스는 컴파일만 했으며 실행하지 않았습니다.

## 수동 검증 체크리스트

- [ ] 지원 iOS 및 Spotify 빌드에서 설치·재실행하고 설정 화면과 저장 기본값을 확인합니다.
- [ ] 무선/유선 출력에서 FLAC·ALAC·PCM 매칭, 정렬, 실제 출력 표시를 확인합니다. 일시정지,
  탐색, 건너뛰기, 출력 변경, 곡 전환과 진행 중 다운로드 취소도 확인합니다.
- [ ] Wi-Fi/모바일 데이터별 사전 준비 범위와 10초 병렬 비교 동작을 확인합니다. 만료 세션,
  자동 재인증, 사용자 개입이 필요한 인증 창의 표시·취소도 확인합니다.
- [ ] Spotify queue controller의 현재 곡·기록 행·25곡 제한·재생 동작을 확인합니다. Apple
  Music 스타일에서는 기존 10곡 기록과 carry 동작이 그대로인지, 해당 스타일에서 폴백한
  Spotify 목록은 읽기 전용인지 확인합니다.
- [ ] 플레이어 정지 커버, 채우기 배경, 품질 팝오버를 밝기·아트워크·동영상 전환과 함께 확인합니다.
- [ ] `WIREGUARD=1` 빌드, 터널 초기화·요청 경로와 실제 peer 연결을 확인하고, `WIREGUARD=0`
  빌드에서 터널 요청이 직접 연결로 우회하지 않는지 확인합니다.
- [ ] 최종 IPA를 서명·설치한 뒤 로그인, 실제 스트리밍 대체, 곡 전환 및 앱 재시작을 확인합니다.
