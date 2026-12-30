# 블로그 새 글 목록(RSS)을 받아 blog.json 과 photos/blog 사진을 만든다.
# 깃허브가 한 시간마다 실행한다 (.github/workflows/blog.yml).
# 받아 오지 못하면 아무것도 바꾸지 않아서, 홈페이지에는 전에 받은 글이 그대로 남는다.
param(
  [string]$Rss = 'https://rss.blog.naver.com/handoktool.xml',
  [string]$Root = '.'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$BlogId   = 'handoktool'
$Category = '납품현장'   # 이 카테고리에 쓴 글만 보여 준다
$Count    = 6            # 보여 줄 글 수
$Least    = 3            # 이보다 적게 받으면 바꾸지 않는다

function Stop-Quietly([string]$Why) { Write-Host "::warning::$Why"; exit 0 }

$Root = (Resolve-Path $Root).Path
$photoDir = Join-Path $Root 'photos/blog'
$jsonPath = Join-Path $Root 'blog.json'

# 1. 글 목록 받기
$xml = New-Object System.Xml.XmlDocument
$xml.XmlResolver = $null
try {
  if (Test-Path $Rss) { $xml.Load((Resolve-Path $Rss).Path) }
  else {
    $tmp = [IO.Path]::GetTempFileName()
    Invoke-WebRequest -Uri $Rss -OutFile $tmp -TimeoutSec 30 -UseBasicParsing
    $xml.Load($tmp)
  }
} catch { Stop-Quietly "블로그 글 목록을 받지 못했습니다: $($_.Exception.Message)" }

$items = @($xml.SelectNodes('//channel/item'))
Write-Host "받은 글 $($items.Count)개"

# 2. 납품현장 글만 골라 사진과 함께 담기
New-Item -ItemType Directory -Force $photoDir | Out-Null
$posts = @()
foreach ($item in $items) {
  if ($posts.Count -ge $Count) { break }
  $cat = $item.SelectSingleNode('category')
  if (-not $cat -or $cat.InnerText.Trim() -ne $Category) { continue }

  $link = $item.SelectSingleNode('link').InnerText.Trim()
  if ($link -notmatch "^https?://(m\.)?blog\.naver\.com/$BlogId/(\d+)") { continue }
  $id = $Matches[2]
  $title = [Net.WebUtility]::HtmlDecode($item.SelectSingleNode('title').InnerText).Trim()
  if (-not $title) { continue }

  $file = Join-Path $photoDir "$id.jpg"
  if (-not (Test-Path $file)) {
    $desc = $item.SelectSingleNode('description')
    if (-not $desc -or $desc.InnerText -notmatch '<img[^>]+src="(https://[a-z0-9.-]+\.pstatic\.net/[^"]+)"') { Write-Host "사진이 없는 글은 건너뜀: $title"; continue }
    $src = [Net.WebUtility]::HtmlDecode($Matches[1])
    # 큰 사진을 먼저 받아 보고, 안 되면 목록에 적힌 작은 사진을 받는다
    foreach ($url in @(($src -replace '\?.*$', '') + '?type=w2'; $src)) {
      try { Invoke-WebRequest -Uri $url -OutFile $file -TimeoutSec 30 -UseBasicParsing; break }
      catch { if (Test-Path $file) { Remove-Item $file } }
    }
    if (-not (Test-Path $file)) { Write-Host "사진을 받지 못한 글은 건너뜀: $title"; continue }
  }
  $posts += [ordered]@{ title = $title; url = "https://blog.naver.com/$BlogId/$id"; photo = "photos/blog/$id.jpg" }
}
Write-Host "홈페이지에 넣을 글 $($posts.Count)개"
if ($posts.Count -lt $Least) { Stop-Quietly "'$Category' 글이 $($posts.Count)개뿐이라 바꾸지 않았습니다." }

# 3. 저장하고, 더는 안 쓰는 사진 치우기
[IO.File]::WriteAllText($jsonPath, (ConvertTo-Json -InputObject @($posts) -Depth 3), (New-Object System.Text.UTF8Encoding $false))
$keep = $posts | ForEach-Object { Split-Path $_.photo -Leaf }
Get-ChildItem $photoDir -Filter '*.jpg' | Where-Object { $keep -notcontains $_.Name } | Remove-Item
