"""
Entende a pergunta. Tudo passa primeiro pela LLM (Ollama), que escolhe a ação,
o nome e o trecho de período. As regras são só a reserva, para quando a LLM
estiver fora do ar, demorar demais ou não reconhecer a pergunta. A LLM nunca
gera SQL, datas nem o texto da resposta.
"""

import json
import logging
import os
import re
import urllib.request

from periodo import normalizar

logger = logging.getLogger(__name__)

ACOES_COM_NOME = ("STATUS_CLIENTE", "PAGAMENTO_CLIENTE", "TELEFONE", "ENDERECO")
ACOES = ACOES_COM_NOME + ("PEDIDOS_PENDENTES", "USUARIOS_ATIVOS", "CLIENTES_ATIVOS", "FATURAMENTO")

REGRAS = [
    ("TELEFONE", r"telefone|whats|numero d|contato|celular"),
    ("ENDERECO", r"endereco|onde (mora|fica)"),
    ("PAGAMENTO_CLIENTE", r"pagamento|pag(ou|o|a)\b|dev(e|endo)\b|falta pagar|sinal"),
    ("USUARIOS_ATIVOS", r"usuarios?"),
    ("CLIENTES_ATIVOS", r"clientes ativos|(listar?|quais|quem).*clientes"),
    ("FATURAMENTO", r"faturamento|faturei|lucro|vendi|vendas"),
    ("PEDIDOS_PENDENTES", r"pendente|atrasad|para entregar|entregas|encomendas"),
    ("STATUS_CLIENTE", r"status|situacao|andamento|pedidos? d"),
]

NAO_E_NOME = {
    "pagamento", "pagamentos", "pedido", "pedidos", "status", "situacao", "telefone", "endereco",
    "numero", "contato", "celular", "whatsapp", "hoje", "amanha", "meu", "meus", "minha", "minhas",
    "atual", "producao", "entrega", "cliente", "andamento",
}


def limpar_nome(nome):
    """Tira artigos e sobras da fala: "da cliente Maria, por favor" -> "Maria"."""
    nome = re.sub(r"[?.!,]", " ", nome or "")
    nome = re.sub(r"^\s*((d?[ao]s?|de|cliente|senhora?|dona|seu)\s+)+", "", nome.strip(), flags=re.I)
    nome = re.sub(r"\s+(por favor|para mim|pra mim|agora)\s*$", "", nome, flags=re.I)
    return " ".join(nome.split())


def extrair_nome(texto):
    for m in re.finditer(r"\b(?:d[aoe]|cliente)\s+(?=(\S+))", texto, flags=re.I):
        primeira = normalizar(m.group(1)).strip("?.!,")
        if primeira in NAO_E_NOME or primeira in ("a", "o", "cliente"):
            continue
        return limpar_nome(texto[m.end():])
    return ""


def por_regras(texto):
    normalizado = normalizar(texto)
    for acao, padrao in REGRAS:
        if re.search(padrao, normalizado):
            return acao, extrair_nome(texto) if acao in ACOES_COM_NOME else ""
    return None, ""


PROMPT = """Classifique a pergunta da dona de uma confeitaria. Responda apenas JSON:
{"acao": "...", "nome": "...", "periodo": "..."}
Acoes:
PEDIDOS_PENDENTES: o que falta fazer ou entregar
STATUS_CLIENTE: andamento dos pedidos de um cliente
PAGAMENTO_CLIENTE: se um cliente pagou ou quanto deve
TELEFONE: telefone ou numero de um cliente
ENDERECO: endereco de um cliente, onde mora
USUARIOS_ATIVOS: usuarios do sistema
CLIENTES_ATIVOS: lista de clientes
FATURAMENTO: quanto vendeu ou recebeu
NENHUMA: outro assunto
"nome" e "periodo" são copiados da pergunta, ou vazios.
Exemplos:
o que ainda falta eu entregar essa semana -> {"acao":"PEDIDOS_PENDENTES","nome":"","periodo":"essa semana"}
a Carla já me pagou -> {"acao":"PAGAMENTO_CLIENTE","nome":"Carla","periodo":""}
em que pé está a encomenda do Pedro -> {"acao":"STATUS_CLIENTE","nome":"Pedro","periodo":""}
me passa o número da Bia -> {"acao":"TELEFONE","nome":"Bia","periodo":""}
onde o Carlos mora -> {"acao":"ENDERECO","nome":"Carlos","periodo":""}
Pergunta: """


def por_llm(texto):
    url = os.environ.get("OLLAMA_URL")
    if not url:
        return None, "", ""
    corpo = json.dumps({
        "model": os.environ.get("MODEL_NAME", "qwen2.5:1.5b"),
        "prompt": PROMPT + texto,
        "stream": False,
        "format": "json",
        "keep_alive": -1,
        "options": {"temperature": 0, "num_predict": 80, "num_ctx": 1024},
    }).encode()
    try:
        pedido = urllib.request.Request(url, data=corpo, headers={"Content-Type": "application/json"})
        # A Alexa desiste em 8 s: a LLM tem no máximo 5.
        with urllib.request.urlopen(pedido, timeout=5) as resposta:
            saida = json.loads(json.loads(resposta.read())["response"])
        acao = str(saida.get("acao", "")).upper()
        nome = limpar_nome(str(saida.get("nome") or ""))
        periodo = str(saida.get("periodo") or "")
    except Exception as erro:  # LLM fora do ar ou lenta não derruba a skill
        logger.warning("LLM indisponível: %s", type(erro).__name__)
        return None, "", ""
    if acao not in ACOES:
        return None, "", ""
    # Nome que não está na pergunta foi inventado pelo modelo.
    if nome and normalizar(nome) not in normalizar(texto):
        nome = ""
    if periodo and normalizar(periodo) not in normalizar(texto):
        periodo = ""
    return acao, nome, periodo


def interpretar(texto):
    """Devolve (acao, nome, periodo); acao é None se ninguém entendeu."""
    acao, nome, periodo = por_llm(texto)
    origem = "llm"
    if not acao:
        acao, nome = por_regras(texto)
        origem = "regras"
    elif acao in ACOES_COM_NOME and not nome:
        nome = extrair_nome(texto)
    logger.info("origem=%s acao=%s", origem, acao)
    return acao, nome, periodo
