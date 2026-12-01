"""Pipeline completo: Staging -> (simulação opcional) -> DW -> verificações.

Uso:
    python -m src.orchestration.executar_pipeline                  # só o arquivo real
    python -m src.orchestration.executar_pipeline --simulacao      # inclui snapshots SIMULADOS
    python -m src.orchestration.executar_pipeline --forcar --data-referencia 2026-04-30
        # recarrega o arquivo real mesmo já carregado (extrato novo com o mesmo nome)

Códigos de saída: 0 sucesso | 1 erro | 2 divergência nas verificações | 3 já em execução.
Cada execução fica registrada em dw.controle_execucao e em logs/pipeline.log.
"""
import argparse
import sys
import time
import uuid
from dataclasses import dataclass
from datetime import date

from src.config import (COD_DIVERGENCIA, COD_EM_EXECUCAO, COD_ERRO, COD_OK,
                        DATA_REFERENCIA_REAL, DIR_SIMULACAO)
from src.extraction.leitura import CAMINHO_CSV
from src.loading.carga_dw import carregar_dw
from src.loading.carga_staging import ArquivoJaCarregado, carregar_staging
from src.loading.conexao import criar_engine
from src.orchestration.execucao import (ExecucaoEmAndamento, abrir_execucao,
                                        fechar_execucao, trava_execucao, vincular_lotes)
from src.orchestration.logs import configurar_logging
from src.simulation.gerar_snapshots import carregar_manifesto, gerar_snapshots
from src.validation.historico import validar_historico
from src.validation.reconciliacao import reconciliar_todos

STATUS_POR_CODIGO = {COD_OK: "SUCESSO", COD_ERRO: "FALHA", COD_DIVERGENCIA: "DIVERGENCIA"}


@dataclass
class Resultado:
    codigo: int = COD_OK
    etapa_falha: str | None = None
    erro: str | None = None
    lotes_staging: int = 0
    lotes_dw: int = 0
    linhas_fato: int = 0
    verificacoes_total: int = 0
    verificacoes_falhas: int = 0

    def campos_registro(self) -> dict:
        return {
            "status": STATUS_POR_CODIGO[self.codigo],
            "codigo_saida": self.codigo,
            "etapa_falha": self.etapa_falha,
            "mensagem_erro": self.erro,
            "lotes_staging": self.lotes_staging,
            "lotes_dw": self.lotes_dw,
            "linhas_fato": self.linhas_fato,
            "verificacoes_total": self.verificacoes_total,
            "verificacoes_falhas": self.verificacoes_falhas,
        }


class _Parser(argparse.ArgumentParser):
    """Erro de uso vira exceção, para não colidir com o código 2 (divergência)."""

    def error(self, message):
        raise ValueError(message)


def _ler_argumentos(argv):
    parser = _Parser(description="Pipeline do Data Warehouse Telco")
    parser.add_argument("--simulacao", action="store_true",
                        help="inclui os snapshots SIMULADOS (histórico e carga incremental)")
    parser.add_argument("--forcar", action="store_true",
                        help="recarrega o arquivo real mesmo já carregado; exige --data-referencia")
    parser.add_argument("--data-referencia", metavar="AAAA-MM-DD",
                        help="data de referência do arquivo real (só com --forcar)")
    args = parser.parse_args(argv)
    if args.forcar and not args.data_referencia:
        raise ValueError("--forcar exige --data-referencia")
    if args.data_referencia and not args.forcar:
        raise ValueError("--data-referencia só pode ser usada com --forcar")
    if args.data_referencia:
        try:
            args.data_referencia = date.fromisoformat(args.data_referencia)
        except ValueError:
            raise ValueError("--data-referencia deve estar no formato AAAA-MM-DD") from None
    return args


def _staging(logger, caminho, data_referencia, simulado, forcar=False) -> bool:
    """Carrega um arquivo na Staging. Devolve True se criou um lote novo."""
    rotulo = "SIMULADO" if simulado else "real"
    try:
        id_lote = carregar_staging(caminho, data_referencia, simulado, forcar)
    except ArquivoJaCarregado as aviso:
        logger.warning("%s. Staging mantida.", aviso)
        return False
    logger.info("staging: %s (%s, ref. %s) -> lote %s", caminho.name, rotulo, data_referencia, id_lote)
    return True


def _executar_etapas(args, logger) -> Resultado:
    """Roda as etapas em sequência. Qualquer exceção interrompe o fluxo (falha crítica)."""
    resultado = Resultado()
    etapa = "STAGING"
    try:
        inicio = time.perf_counter()
        logger.info("[1/4] Staging (arquivo real)")
        data_real = args.data_referencia or DATA_REFERENCIA_REAL
        if _staging(logger, CAMINHO_CSV, data_real, False, args.forcar):
            resultado.lotes_staging += 1

        etapa = "SIMULACAO"
        if args.simulacao:
            logger.info("[2/4] Simulação (DADOS SIMULADOS, não representam clientes reais)")
            if not (DIR_SIMULACAO / "manifesto.json").exists():
                gerar_snapshots()
            for item in carregar_manifesto():
                carregou = _staging(logger, DIR_SIMULACAO / item["arquivo"],
                                    date.fromisoformat(item["data_referencia"]), True)
                resultado.lotes_staging += int(carregou)
        else:
            logger.info("[2/4] Simulação: ignorada (use --simulacao)")
        logger.info("staging concluído em %.1fs", time.perf_counter() - inicio)

        etapa = "DW"
        inicio = time.perf_counter()
        logger.info("[3/4] Data Warehouse")
        resumos = carregar_dw()
        if not resumos:
            logger.info("DW em dia: nenhum lote pendente")
        for r in resumos:
            logger.info("dw: %s", r)
        resultado.lotes_dw = len(resumos)
        resultado.linhas_fato = sum(int(r.get("linhas_fato") or 0) for r in resumos)
        logger.info("DW concluído em %.1fs", time.perf_counter() - inicio)

        etapa = "VERIFICACAO"
        inicio = time.perf_counter()
        logger.info("[4/4] Verificações")
        itens = []
        for item in reconciliar_todos():
            marca = "SIM" if item["simulado"] else "real"
            itens.append((item["ok"], f"lote {item['lote']} ({marca}) {item['metrica']}: "
                                      f"pandas={item['pandas']} dw={item['dw']}"))
        for item in validar_historico():
            itens.append((item["ok"], f"{item['verificacao']}: "
                                      f"esperado={item['esperado']} obtido={item['obtido']}"))
        for ok, mensagem in itens:
            (logger.info if ok else logger.error)("%s %s", "OK        " if ok else "DIVERGENTE", mensagem)
        resultado.verificacoes_total = len(itens)
        resultado.verificacoes_falhas = sum(1 for ok, _ in itens if not ok)
        logger.info("verificações concluídas em %.1fs", time.perf_counter() - inicio)

        if resultado.verificacoes_falhas:
            resultado.codigo = COD_DIVERGENCIA
            resultado.etapa_falha = "VERIFICACAO"
            resultado.erro = f"{resultado.verificacoes_falhas} verificação(ões) divergente(s)"
            logger.error("o DW não bate com o gabarito (%s)", resultado.erro)
        return resultado
    except Exception as erro:
        logger.exception("falha na etapa %s", etapa)
        resultado.codigo = COD_ERRO
        resultado.etapa_falha = etapa
        resultado.erro = f"{type(erro).__name__}: {erro}"
        return resultado


def _executar_com_registro(engine, args, logger, run_id, modo, arquivo_log) -> Resultado:
    id_execucao, inicio = abrir_execucao(engine, run_id, modo, args.forcar, arquivo_log)
    logger.info("execução registrada | id_execucao=%s", id_execucao)
    try:
        resultado = _executar_etapas(args, logger)
    except KeyboardInterrupt:
        resultado = Resultado(COD_ERRO, "INTERRUPCAO", "KeyboardInterrupt")
        logger.error("execução interrompida pelo usuário")
        _registrar_fim(engine, id_execucao, inicio, resultado, logger)
        raise
    _registrar_fim(engine, id_execucao, inicio, resultado, logger)
    return resultado


def _registrar_fim(engine, id_execucao, inicio, resultado, logger) -> None:
    """Falha ao registrar o fim não pode esconder o resultado real da execução."""
    try:
        vincular_lotes(engine, id_execucao, inicio)
        fechar_execucao(engine, id_execucao, **resultado.campos_registro())
    except Exception:
        logger.exception("não foi possível registrar o fim da execução")


def main(argv=None) -> int:
    try:
        args = _ler_argumentos(argv)
    except ValueError as erro:
        print(f"ERRO: argumentos inválidos: {erro}", file=sys.stderr)
        return COD_ERRO

    run_id = uuid.uuid4().hex[:8]
    logger, arquivo_log = configurar_logging(run_id)
    modo = "SIMULACAO" if args.simulacao else "REAL"
    logger.info("Pipeline iniciado | modo=%s forcar=%s", modo, args.forcar)

    try:
        engine = criar_engine()
        with trava_execucao(engine, logger=logger):
            resultado = _executar_com_registro(engine, args, logger, run_id, modo, arquivo_log)
    except ExecucaoEmAndamento:
        logger.warning("outra execução do pipeline está em andamento; esta foi ignorada")
        return COD_EM_EXECUCAO
    except Exception:
        logger.exception("não foi possível executar o pipeline")
        return COD_ERRO

    if resultado.codigo == COD_OK:
        logger.info("Pipeline concluído com sucesso")
    logger.info("Pipeline finalizado | codigo_saida=%s", resultado.codigo)
    return resultado.codigo


if __name__ == "__main__":
    sys.exit(main())
