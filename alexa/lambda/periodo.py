"""
Transforma o período falado ("nos próximos 7 dias", "semana que vem") em
datas. Feito em código, e não pela LLM, para as datas nunca serem inventadas.
"""

import re
import unicodedata
from datetime import date, datetime, timedelta, timezone

NUMEROS = {
    "um": 1, "uma": 1, "dois": 2, "duas": 2, "tres": 3, "quatro": 4, "cinco": 5,
    "seis": 6, "sete": 7, "oito": 8, "nove": 9, "dez": 10, "onze": 11, "doze": 12,
    "treze": 13, "quatorze": 14, "catorze": 14, "quinze": 15, "vinte": 20,
    "trinta": 30, "sessenta": 60, "noventa": 90,
}
DIAS_SEMANA = ["segunda", "terca", "quarta", "quinta", "sexta", "sabado", "domingo"]


def normalizar(texto):
    sem_acento = unicodedata.normalize("NFKD", (texto or "").lower())
    return "".join(c for c in sem_acento if not unicodedata.combining(c)).strip()


def hoje():
    # Horário de Brasília (sem horário de verão desde 2019).
    return datetime.now(timezone(timedelta(hours=-3))).date()


def _fim_do_mes(dia):
    proximo = date(dia.year + dia.month // 12, dia.month % 12 + 1, 1)
    return proximo - timedelta(days=1)


def interpretar_periodo(texto, referencia=None):
    """
    Devolve (inicio, fim, descricao). inicio ou fim podem ser None (sem limite).
    Devolve None se há um período no texto que não foi entendido.
    """
    h = referencia or hoje()
    t = normalizar(texto)
    t = re.sub(r"\b(por favor|para mim|pra mim)\b", "", t).strip(" ?.!,")

    if t in ("", "agora", "hoje em dia", "no momento", "atualmente", "no total"):
        return (None, None, "no total")
    if "atrasad" in t:
        return (None, h - timedelta(days=1), "em atraso")
    if "depois de amanha" in t:
        d = h + timedelta(days=2)
        return (d, d, "para depois de amanhã")
    if "amanha" in t:
        d = h + timedelta(days=1)
        return (d, d, "para amanhã")
    if re.search(r"\bhoje\b", t):
        return (h, h, "para hoje")

    numero = r"(\d+|" + "|".join(NUMEROS) + r")"
    m = re.search(numero + r"\s+(dia|semana|mes)", t)
    if m:
        n = int(m.group(1)) if m.group(1).isdigit() else NUMEROS[m.group(1)]
        if n > 3650:
            return None
        dias = n * {"dia": 1, "semana": 7, "mes": 30}[m.group(2)]
        unidade = {"dia": ("dia", "dias"), "semana": ("semana", "semanas"), "mes": ("mês", "meses")}[m.group(2)]
        return (h, h + timedelta(days=dias), f"nos próximos {n} {unidade[n > 1]}")

    domingo = h + timedelta(days=6 - h.weekday())
    if "fim de semana" in t or "final de semana" in t:
        sabado = domingo - timedelta(days=1)
        return (max(sabado, h), domingo, "no fim de semana")
    if re.search(r"semana que vem|proxima semana", t):
        return (domingo + timedelta(days=1), domingo + timedelta(days=7), "na semana que vem")
    if "semana" in t:
        return (h, domingo, "nesta semana")
    if re.search(r"mes que vem|proximo mes", t):
        inicio = _fim_do_mes(h) + timedelta(days=1)
        return (inicio, _fim_do_mes(inicio), "no mês que vem")
    if re.search(r"\bmes\b", t):
        return (h, _fim_do_mes(h), "neste mês")

    for indice, nome in enumerate(DIAS_SEMANA):
        if re.search(rf"\b{nome}\b", t):
            d = h + timedelta(days=(indice - h.weekday()) % 7)
            if re.search(r"\bate\b", t):
                return (h, d, f"até {d.day} do {d.month}")
            return (d, d, f"para o dia {d.day} do {d.month}")

    return None


# Datas que a pessoa pode citar e que não sabemos calcular.
NAO_SUPORTADO = (r"\bdia \d+|natal|pascoa|ano|feriado|janeiro|fevereiro|marco|abril|\bmaio\b|junho|julho|"
                 r"agosto|setembro|outubro|novembro|dezembro")


def periodo_da_pergunta(pergunta, trecho_llm=""):
    """
    Escolhe, numa frase livre, o texto que vai para interpretar_periodo. Se há
    uma data que não entendemos, devolve esse texto para a skill pedir de novo.
    """
    if interpretar_periodo(pergunta) is not None:
        return pergunta
    citado = re.search(rf"\b({NAO_SUPORTADO})\b", normalizar(pergunta))
    if citado:
        return citado.group(0)
    return trecho_llm if re.search(r"\d", trecho_llm) else ""
