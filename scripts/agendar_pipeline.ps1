<#
.SYNOPSIS
    Cria (ou atualiza) a tarefa agendada do pipeline no Windows Task Scheduler.

.DESCRIPTION
    Usa o Python da .venv do projeto e define a pasta de trabalho como a raiz do projeto,
    para que imports e caminhos funcionem como no terminal. Nada é fixo no script: os
    caminhos saem da localização dele.

    A tarefa roda com a sua conta, apenas com o usuário conectado (a autenticação do
    SQL Server é a do Windows). O Task Scheduler guarda o código de saída do pipeline
    em "Último resultado": 0 = sucesso; qualquer outro valor = atenção.

.EXAMPLE
    .\scripts\agendar_pipeline.ps1 -Hora 06:00
    .\scripts\agendar_pipeline.ps1 -Hora 07:30 -NomeTarefa Pipeline_Telco_DW_Teste
    Start-ScheduledTask -TaskName Pipeline_Telco_DW          # roda agora, para testar
    Get-ScheduledTaskInfo -TaskName Pipeline_Telco_DW        # LastRunTime e LastTaskResult
    Unregister-ScheduledTask -TaskName Pipeline_Telco_DW -Confirm:$false   # remove
#>
param(
    [string]$Hora = "06:00",
    [string]$NomeTarefa = "Pipeline_Telco_DW",
    [switch]$Simulacao
)

$ErrorActionPreference = "Stop"

$raiz = Split-Path -Parent $PSScriptRoot
$python = Join-Path $raiz ".venv\Scripts\python.exe"
if (-not (Test-Path $python)) {
    throw "Python da .venv não encontrado em: $python. Crie o ambiente virtual antes de agendar."
}

$argumentos = "-m src.orchestration.executar_pipeline"
if ($Simulacao) { $argumentos += " --simulacao" }

$acao = New-ScheduledTaskAction -Execute $python -Argument $argumentos -WorkingDirectory $raiz
$gatilho = New-ScheduledTaskTrigger -Daily -At $Hora
$configuracao = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Hours 2)

Register-ScheduledTask -TaskName $NomeTarefa `
    -Action $acao -Trigger $gatilho -Settings $configuracao `
    -Description "Pipeline do Data Warehouse Telco (Staging, DW e verificações)" `
    -Force | Out-Null

Write-Host "Tarefa '$NomeTarefa' registrada: todos os dias às $Hora."
Write-Host "Programa : $python"
Write-Host "Argumentos: $argumentos"
Write-Host "Pasta     : $raiz"
Write-Host "Teste agora com: Start-ScheduledTask -TaskName $NomeTarefa"
