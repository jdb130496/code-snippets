# merge-and-append.ps1

$SourceFolder = "D:\dev\tmp"
$TargetDocx   = "D:\OneDrive - 0yt2k\AI Chat Sessions\chatgpt-gpt6-mini-LLVM_Build_Troubleshooting-29122026.docx"
$TempMerged   = Join-Path $SourceFolder "_merged.md"
$TempDocx     = Join-Path $SourceFolder "_new_section.docx"

# 1. Sort .md files by LastWriteTime using full precision (Ticks = 100ns units,
#    so even files with the same displayed second will sort correctly)
$files = Get-ChildItem -Path $SourceFolder -Filter *.md |
         Where-Object { $_.Name -ne "_merged.md" } |
         Sort-Object { $_.LastWriteTime.Ticks }

if ($files.Count -eq 0) {
    Write-Host "No .md files found in $SourceFolder"
    exit
}

Write-Host "Merging $($files.Count) files in this order:"
$files | ForEach-Object { Write-Host "  $($_.LastWriteTime.ToString('o'))  $($_.Name)" }

# 2. Strip YAML frontmatter from each file; body already contains its own heading
$mergedContent = @()
foreach ($f in $files) {
    $raw = Get-Content -Path $f.FullName -Raw

    if ($raw -match '(?s)^---\s*\n.*?\n---\s*\n(.*)$') {
        $body = $Matches[1]
    } else {
        $body = $raw
    }

    $mergedContent += $body
    $mergedContent += "`n`n\newpage`n`n"
}
Set-Content -Path $TempMerged -Value ($mergedContent -join "`n") -Encoding UTF8

# 3. Convert merged markdown to a standalone docx (math-dollar parsing off,
#    and no YAML metadata block reaches pandoc anymore)
pandoc $TempMerged -f markdown-tex_math_dollars -o $TempDocx

# 4. Append that new docx's content into the existing target docx using python-docx
$pythonScript = @'
import sys
from docx import Document
from docx.oxml.ns import qn
import copy

target_path, new_path = sys.argv[1], sys.argv[2]

target = Document(target_path)
new = Document(new_path)

# Force a page break before the appended section
target.add_page_break()

# Append every block-level element (paragraphs, tables) from the new doc, in order
for element in new.element.body:
    if element.tag == qn('w:sectPr'):
        continue  # skip section properties
    target.element.body.append(copy.deepcopy(element))

target.save(target_path)
print(f"Appended into {target_path}")
'@

$tmpPy = Join-Path $env:TEMP "append_docx.py"
Set-Content -Path $tmpPy -Value $pythonScript -Encoding UTF8

python $tmpPy $TargetDocx $TempDocx

Write-Host "Done."