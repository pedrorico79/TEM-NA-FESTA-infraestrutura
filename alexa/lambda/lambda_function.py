"""
Entrada da skill "Tem na Festa" na AWS Lambda. A Alexa invoca a função
direto (sem HTTPS nem domínio). Dados de clientes não vão para o log.
"""

import logging
import os
import re

import respostas
from interpretador import interpretar
from periodo import periodo_da_pergunta

logger = logging.getLogger()
logger.setLevel(logging.INFO)

AJUDA = ("Comece com quero saber e pergunte do seu jeito. Por exemplo: "
         "quero saber o que falta entregar essa semana, ou: quero saber o telefone da Maria.")

def _falar(texto, encerrar=False):
    texto = re.sub(r"[<>&\"']", " ", texto)[:6000]
    resposta = {"outputSpeech": {"type": "PlainText", "text": texto}, "shouldEndSession": encerrar}
    if not encerrar:
        resposta["reprompt"] = {"outputSpeech": {"type": "PlainText", "text": "Posso ajudar com mais alguma coisa?"}}
    return {"version": "1.0", "response": resposta}


def _slot(intent, nome):
    return (intent.get("slots", {}).get(nome) or {}).get("value") or ""


def lambda_handler(evento, contexto):
    skill_id = (evento.get("context", {}).get("System", {}).get("application", {}).get("applicationId")
                or evento.get("session", {}).get("application", {}).get("applicationId"))
    esperado = os.environ.get("ALEXA_SKILL_ID")
    if not esperado or skill_id != esperado:
        raise PermissionError("Skill não autorizada")

    pedido = evento["request"]
    if pedido["type"] == "LaunchRequest":
        return _falar("Bem-vinda ao Tem na Festa. Diga quero saber e faça sua pergunta.")
    if pedido["type"] != "IntentRequest":
        return {"version": "1.0", "response": {}}

    intent = pedido["intent"]
    nome_intent = intent["name"]
    logger.info("intent=%s", nome_intent)

    if nome_intent in ("AMAZON.StopIntent", "AMAZON.CancelIntent"):
        return _falar("Até logo!", encerrar=True)
    if nome_intent == "AMAZON.HelpIntent":
        return _falar(AJUDA)

    try:
        if nome_intent == "Tem_Na_Festa":
            pergunta = _slot(intent, "pergunta")
            acao, nome, trecho = interpretar(pergunta) if pergunta else (None, "", "")
            if acao:
                periodo = periodo_da_pergunta(pergunta, trecho) if acao == "PEDIDOS_PENDENTES" else ""
                return _falar(respostas.executar(acao, nome, periodo))
        return _falar("Desculpe, não entendi. " + AJUDA)
    except Exception as erro:
        logger.error("falha na consulta: %s", type(erro).__name__, exc_info=True)
        return _falar("Não consegui consultar o banco agora. Tente de novo em instantes.")
