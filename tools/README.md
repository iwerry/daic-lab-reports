# Coletor DAIC Reports

O coletor executa tarefas do DAIC, salva o log completo localmente e publica métricas selecionadas em docs/runs. O repositório é público. A publicação usa Git e a autenticação já configurada no Windows. Nenhuma senha ou token é solicitado pelo script.

## Instalação no DAIC01

Baixe Invoke-DAICReport.ps1 do GitHub para D:\WWW\DAIC\setup\Invoke-DAICReport.ps1. O comando abaixo usa a URL do arquivo oficial deste repositório.

```powershell
New-Item -ItemType Directory -Path "D:\WWW\DAIC\setup" -Force | Out-Null
Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/iwerry/daic-lab-reports/main/tools/Invoke-DAICReport.ps1" -OutFile "D:\WWW\DAIC\setup\Invoke-DAICReport.ps1"
```

## Uso

```powershell
& "D:\WWW\DAIC\setup\Invoke-DAICReport.ps1" -Task session-bench
& "D:\WWW\DAIC\setup\Invoke-DAICReport.ps1" -Task test
& "D:\WWW\DAIC\setup\Invoke-DAICReport.ps1" -Task prefill-check
& "D:\WWW\DAIC\setup\Invoke-DAICReport.ps1" -Task generation-compare
& "D:\WWW\DAIC\setup\Invoke-DAICReport.ps1" -Task test-suite -Compare -Tokens 32
```

Também aceita build, cuda-check, -Cpu para tarefas compatíveis e -LocalOnly para impedir publicação. O coletor compila o release antes das tarefas de inferência. Test-suite com comparação pode demorar bastante.

## Dados

Cada execução guarda raw.txt, metadata.json e public.txt em reports/runs/<id> no projeto local. O relatório de suíte e o log de compilação, quando gerados, também ficam locais. O texto público contém versão do runtime, horários com fuso, código de saída, hashes, nome do GGUF, parâmetros numéricos e métricas reconhecidas. O prompt, respostas, argumentos completos, caminhos locais e logs brutos ficam locais. O hash do prompt permite identificar repetições; revise se o conteúdo for sensível.

O clone separado em setup/reports-github recebe apenas o texto público e o índice. O script usa pull fast-forward, commit e push sem force. Se Git ou autenticação falhar, o relatório local é preservado. Revise alterações pendentes no clone antes de repetir a publicação.

O relatório inicial importado de uma saída de terminal tem horário de execução desconhecido. Novas execuções recebem horário de início e fim automaticamente.
