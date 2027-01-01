# Export a generated BloodTorch model with BPE merges to GGUF and compare its token IDs and
# predictions with llama.cpp. Needs llama-tokenize, and llama_logits for the predictions,
# from the llama.cpp build of verify/gguf/CMakeLists.txt, see docs/gguf-verification.md. No Python.
#
#   1. The export succeeds with a warning, and an export of two tokens with the same text
#      is refused with status 1 and leaves nothing.
#   2. Every pre-tokenizer rule of llama.cpp tokenizes generated texts. BloodTorch's IDs
#      must match for a rule to be usable. The expected result is that none does.
#   3. The file names no rule, and llama.cpp says so when it loads it.
#   4. The logits and a greedy continuation match BloodTorch for the same IDs, and two
#      wrong copies of the file fail the same comparison. With -GreedyOnly only the
#      continuation is compared, through llama-server instead of llama_logits.
param(
    [Parameter(Mandatory)][string]$LlamaBuild,
    # llama.cpp source at the tested revision. The rule names then come from
    # src/llama-vocab.cpp instead of the list below.
    [string]$LlamaSource,
    # Skip step 4 when the build has neither llama_logits.exe nor llama-server.exe.
    [switch]$TokenizerOnly,
    # Step 4 with llama-server.exe, on the CPU: the greedy continuation only, no logits.
    [switch]$GreedyOnly,
    [string]$Tools = "$PSScriptRoot\..\.tools"
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
$tokenize = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama-tokenize.exe | Select-Object -First 1
$logits = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama_logits.exe | Select-Object -First 1
if (!$tokenize) { throw "llama-tokenize.exe missing below $LlamaBuild" }
$server = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama-server.exe | Select-Object -First 1
if (!$logits -and !$TokenizerOnly -and !($GreedyOnly -and $server)) { throw "llama_logits.exe missing below $LlamaBuild. Pass -GreedyOnly (needs llama-server.exe) or -TokenizerOnly to compare less." }
$rules = 'default', 'llama3', 'llama-v3', 'llama-bpe', 'deepseek-llm', 'deepseek-coder', 'deepseek-v3', 'deepseek3-llm', 'falcon', 'falcon3',
    'falcon-h1', 'mpt', 'starcoder', 'gpt-2', 'phi-2', 'jina-es', 'jina-de', 'jina-v1-en', 'jina-v2-es', 'jina-v2-de', 'jina-v2-code',
    'refact', 'command-r', 'qwen2', 'qwen35', 'stablelm2', 'olmo', 'dbrx', 'smaug-bpe', 'poro-chat', 'chatglm-bpe', 'glm4', 'viking',
    'jais', 'jais2', 'tekken', 'smollm', 'codeshell', 'bloom', 'gpt3-finnish', 'exaone', 'exaone4', 'exaone-moe', 'chameleon',
    'minerva-7b', 'megrez', 'gpt-4o', 'superbpe', 'trillion', 'bailingmoe', 'bailingmoe2', 'llama4', 'pixtral', 'seed-coder',
    'hunyuan', 'hunyuan-dense', 'kimi-k2', 'grok-2', 'afmoe', 'minimax-m2', 'lfm2', 'gigachat', 'youtu', 'solar-open', 'kanana2',
    'tiny_aya', 'joyai-llm', 'a.x-4.0', 'mellum', 'deepseek-r1-qwen', 'sarvam-moe'
if ($LlamaSource) {
    $text = Get-Content -Raw -LiteralPath (Join-Path $LlamaSource 'src\llama-vocab.cpp')
    $rules = @('default') + @([regex]::Matches($text, 'tokenizer_pre\s*==\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) | Select-Object -Unique
    if ($rules.Count -lt 20) { throw "Found only $($rules.Count) rule names in src\llama-vocab.cpp" }
}
. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName
Push-Location $root
try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $export = "$dir\glyphraft-gguf.exe"
    $check = "$dir\ggufcheck.exe"
    blood build glyphraft_gguf.main --release -o $export
    if ($LASTEXITCODE) { throw 'Build of glyphraft-gguf failed' }
    blood build ggufcheck.main --release -o $check
    if ($LASTEXITCODE) { throw 'Build of ggufcheck failed' }
    & $check merges $dir
    if ($LASTEXITCODE) { throw 'Generating the model with merges failed' }
    $names = Get-Content -LiteralPath "$dir\cases.txt" | Where-Object { $_ }

    # 1. The export. Exit status: 0 written, 1 refused model, 2 usage or file error.
    $model = "$dir\merges.gguf"
    $err = & $export "$dir\merges.bt03" $model 2>&1
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $model)) { throw "Export of the model with merges returned $LASTEXITCODE" }
    if (($err -join ' ') -notmatch 'warning: \d+ BPE merges') { throw "The export gave no warning about typed text: $err" }
    "export: status 0 with `"$($err -join ' ')`""
    $err = & $export "$dir\duplicate.bt03" "$dir\duplicate.gguf" 2>&1
    if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath "$dir\duplicate.gguf") -or ($err -join ' ') -notmatch 'same text') { throw "Two tokens with the same text were not refused: status $LASTEXITCODE, $err" }
    if (@(Get-ChildItem -LiteralPath $dir -Filter 'duplicate.gguf*').Count) { throw 'A refused export left a file behind' }
    "export: duplicate token text refused with status 1: $err"

    # 2. Token IDs under every rule.
    function Get-Ids($Gguf, $Case) {
        $out = & $tokenize.FullName -m $Gguf -f "$dir\case-$Case.txt" --ids --no-bos --no-parse-special --log-disable 2>$null
        if ($LASTEXITCODE) { return $null }
        ([regex]::Matches(($out -join ' '), '\d+') | ForEach-Object Value) -join ' '
    }
    function Want-Ids($Case) { (Get-Content -LiteralPath "$dir\case-$Case-ids.txt" | Where-Object { $_ }) -join ' ' }
    # A name that llama.cpp does not know makes loading fail. A made-up name must do that,
    # or "not accepted" below would mean nothing.
    & $check pre 'no-such-rule' $model "$dir\bogus.gguf"
    if ($LASTEXITCODE) { throw 'Writing the copy with a made-up rule failed' }
    if ($null -ne (Get-Ids "$dir\bogus.gguf" 'plain')) { throw 'llama.cpp accepted a made-up pre-tokenizer rule' }
    $accepted = 0
    $control = $false
    $matching = @()
    foreach ($rule in $rules) {
        $file = "$dir\rule.gguf"
        Remove-Item -LiteralPath $file -ErrorAction Ignore
        & $check pre $rule $model $file
        if ($LASTEXITCODE) { throw "Writing the copy with rule $rule failed" }
        if ($null -eq (Get-Ids $file 'plain')) { "rule $rule : not known to this build"; continue }
        $accepted++
        $bad = @($names | Where-Object { (Get-Ids $file $_) -ne (Want-Ids $_) })
        "rule $rule : $($names.Count - $bad.Count) of $($names.Count) cases give BloodTorch's IDs$(if ($bad) { ', differs on ' + ($bad -join ' ') })"
        if (!$bad) { $matching += $rule }
        # The control: the first case has words and single spaces, which GPT-2's rule splits like BloodTorch.
        if ($rule -eq 'gpt-2') {
            $control = $true
            if ($bad -contains 'plain') { throw 'The comparison is broken: rule gpt-2 differs on the plain control text' }
        }
    }
    if (!$control) { throw 'Rule gpt-2 was not accepted, so the comparison has no control' }
    if ($accepted -lt 5) { throw "Only $accepted rules loaded, the list of rule names does not fit this llama.cpp" }
    if ($matching) { throw "Rule $($matching -join ', ') gives BloodTorch's IDs on every case. Use it: set tokenizer.ggml.pre to it and update docs/gguf.md." }
    "no rule of $accepted matches every case"

    # A piece that is itself a token: BloodTorch applies the merges in rank order, which can
    # end in other tokens than the piece. Reported, not judged.
    $route = "$dir\route.gguf"
    & $export "$dir\route.bt03" $route 2>$null
    if ($LASTEXITCODE) { throw 'Export of the route checkpoint failed' }
    & $check pre 'gpt-2' $route "$dir\route-gpt2.gguf"
    "piece that is a token: BloodTorch gives [$(Want-Ids 'route')], llama.cpp under rule gpt-2 gives [$(Get-Ids "$dir\route-gpt2.gguf" 'route')]"

    # 3. The file names no rule, and llama.cpp says so.
    $log = & $tokenize.FullName -m $model -p 'x' --ids --no-bos 2>&1
    if (($log -join "`n") -notmatch 'missing pre-tokenizer type') { throw 'llama.cpp did not report a missing pre-tokenizer type' }
    'file: llama.cpp reports a missing pre-tokenizer type and uses its default'
    if ($null -eq (Get-Ids $model 'plain')) { throw 'llama.cpp cannot load the file without a rule' }

    # 4. Same IDs, same predictions.
    if ($GreedyOnly -and !$logits) {
        # BloodTorch's continuation of the first 64 IDs against llama-server's, on the CPU.
        function Get-ServerGreedy($Gguf) {
            $port = Get-Random -Minimum 20000 -Maximum 40000
            $process = Start-Process -FilePath $server.FullName -PassThru -WindowStyle Hidden -RedirectStandardOutput "$dir\server.out" -RedirectStandardError "$dir\server.err" -ArgumentList @(
                '-m', $Gguf, '--port', $port, '--device', 'none', '-ngl', '0', '-c', '512', '--parallel', '1', '--no-warmup', '-fa', 'off', '-ctk', 'f32', '-ctv', 'f32')
            try {
                $url = "http://127.0.0.1:$port"
                $up = $false
                for ($i = 0; $i -lt 60 -and !$up; $i++) {
                    Start-Sleep -Seconds 1
                    if ($process.HasExited) { throw "llama-server stopped: $(Get-Content -Raw -LiteralPath "$dir\server.err")" }
                    try { $up = (Invoke-RestMethod -Uri "$url/health" -TimeoutSec 2).status -eq 'ok' } catch { }
                }
                if (!$up) { throw 'llama-server did not become ready' }
                $prompt = @(Get-Content -LiteralPath "$dir\merges-ids.txt" | Where-Object { $_ } | Select-Object -First 64 | ForEach-Object { [int]$_ })
                $body = @{ prompt = $prompt; n_predict = 64; temperature = 0; top_k = 1; return_tokens = $true; cache_prompt = $false } | ConvertTo-Json
                (Invoke-RestMethod -Uri "$url/completion" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 120).tokens -join ','
            } finally {
                Stop-Process -Id $process.Id -Force
                $process.WaitForExit()
            }
        }
        $want = ((& $check greedy "$dir\merges.bt03" "$dir\merges-ids.txt" 64 64) -join '').Trim('[', ']')
        if ($LASTEXITCODE) { throw 'BloodTorch could not continue the IDs' }
        if (@($want -split ',' | Sort-Object -Unique).Count -lt 8) { throw 'BloodTorch continues with fewer than 8 different tokens' }
        $got = Get-ServerGreedy $model
        "greedy bloodtorch $want"
        "greedy llama.cpp  $got"
        if ($got -ne $want) { throw 'llama.cpp continues the same IDs differently' }
        foreach ($mode in 'unordered', 'parallel') {
            & $check variant $mode $model "$dir$mode.gguf"
            if ($LASTEXITCODE) { throw "Writing the $mode copy failed" }
            if ((Get-ServerGreedy "$dir$mode.gguf") -eq $want) { throw "The $mode copy gave the same continuation" }
        }
        'greedy continuation matches for the same IDs, and both wrong copies differ. Logits not compared.'
    } elseif ($logits) {
        function Compare-Model($Gguf, $Name) {
            & $logits.FullName $Gguf "$dir\merges-ids.txt" "$dir\$Name.f32" "$dir\$Name-last.f32" 64 64 "$dir\$Name-greedy.txt" 2>$null
            if ($LASTEXITCODE) { throw "llama.cpp could not run $Name" }
            $lines = & $check compare "$dir\merges.bt03" "$dir\merges-ids.txt" "$dir\$Name.f32" "$dir\$Name-last.f32" 64 64 "$dir\$Name-greedy.txt"
            $status = $LASTEXITCODE
            if ($status -gt 1 -or $lines.Count -ne 8) { throw "Comparison of $Name could not run" }
            $lines | ForEach-Object { "$Name $_" }
            $status
        }
        $results = Compare-Model $model 'export'
        $results[0..7]
        if ($results[8] -ne 0) { throw 'llama.cpp differs from BloodTorch for the same IDs' }
        foreach ($mode in 'unordered', 'parallel') {
            & $check variant $mode $model "$dir\$mode.gguf"
            if ($LASTEXITCODE) { throw "Writing the $mode copy failed" }
            $results = Compare-Model "$dir\$mode.gguf" $mode
            $results[0..7]
            if ($results[8] -ne 1) { throw "The $mode copy passed the comparison" }
        }
        'predictions match for the same IDs, and both wrong copies fail'
    } else {
        'predictions: not compared (-TokenizerOnly)'
    }
    $global:LASTEXITCODE = 0
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
