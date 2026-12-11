import {petKey} from './rules.js';
export const ACHIEVEMENTS = [
  {
    "id": "first",
    "name": "Primeiro encontro",
    "description": "Registre seu primeiro animal.",
    "metric": "animals",
    "goal": 1
  },
  {
    "id": "five",
    "name": "Curioso",
    "description": "Registre 5 espécies diferentes.",
    "metric": "animals",
    "goal": 5
  },
  {
    "id": "ten",
    "name": "Explorador",
    "description": "Registre 10 espécies diferentes.",
    "metric": "animals",
    "goal": 10
  },
  {
    "id": "naturalist",
    "name": "Naturalista",
    "description": "Registre 25 espécies diferentes.",
    "metric": "animals",
    "goal": 25
  },
  {
    "id": "fifty",
    "name": "Pesquisador",
    "description": "Registre 50 espécies diferentes.",
    "metric": "animals",
    "goal": 50
  },
  {
    "id": "hundred",
    "name": "Enciclopédia viva",
    "description": "Registre 100 espécies diferentes.",
    "metric": "animals",
    "goal": 100
  },
  {
    "id": "water",
    "name": "Explorador aquático",
    "description": "Registre 10 animais do tipo Água.",
    "metric": "agua",
    "goal": 10
  },
  {
    "id": "earth",
    "name": "Trilhas da terra",
    "description": "Registre 10 animais do tipo Terra.",
    "metric": "terra",
    "goal": 10
  },
  {
    "id": "air",
    "name": "De olho no céu",
    "description": "Registre 10 animais do tipo Ar.",
    "metric": "ar",
    "goal": 10
  },
  {
    "id": "hybrid",
    "name": "Entre mundos",
    "description": "Registre 10 animais do tipo Híbrido.",
    "metric": "hibrido",
    "goal": 10
  },
  {
    "id": "elements",
    "name": "Mestre dos elementos",
    "description": "Registre animais dos quatro tipos.",
    "metric": "types",
    "goal": 4
  },
  {
    "id": "common",
    "name": "Por toda parte",
    "description": "Registre um animal Comum.",
    "metric": "comum",
    "goal": 1
  },
  {
    "id": "uncommon",
    "name": "Achado incomum",
    "description": "Registre um animal Incomum.",
    "metric": "incomum",
    "goal": 1
  },
  {
    "id": "rare",
    "name": "Encontro raro",
    "description": "Registre um animal Raro.",
    "metric": "raro",
    "goal": 1
  },
  {
    "id": "epic",
    "name": "Descoberta épica",
    "description": "Registre um animal Épico.",
    "metric": "epico",
    "goal": 1
  },
  {
    "id": "legend",
    "name": "Lenda viva",
    "description": "Registre um animal Lendário.",
    "metric": "lendario",
    "goal": 1
  },
  {
    "id": "rare_five",
    "name": "Colecionador raro",
    "description": "Registre 5 animais Raros ou superiores.",
    "metric": "rare_plus",
    "goal": 5
  },
  {
    "id": "win1",
    "name": "Primeira vitória",
    "description": "Vença sua primeira batalha.",
    "metric": "wins",
    "goal": 1
  },
  {
    "id": "win5",
    "name": "Combatente",
    "description": "Vença 5 batalhas.",
    "metric": "wins",
    "goal": 5
  },
  {
    "id": "win10",
    "name": "Duelista",
    "description": "Vença 10 batalhas.",
    "metric": "wins",
    "goal": 10
  },
  {
    "id": "win25",
    "name": "Campeão",
    "description": "Vença 25 batalhas.",
    "metric": "wins",
    "goal": 25
  },
  {
    "id": "win50",
    "name": "Veterano",
    "description": "Vença 50 batalhas.",
    "metric": "wins",
    "goal": 50
  },
  {
    "id": "duel1",
    "name": "Na arena",
    "description": "Conclua uma batalha.",
    "metric": "duels",
    "goal": 1
  },
  {
    "id": "duel10",
    "name": "Habitual da arena",
    "description": "Conclua 10 batalhas.",
    "metric": "duels",
    "goal": 10
  },
  {
    "id": "duel25",
    "name": "Espírito competitivo",
    "description": "Conclua 25 batalhas.",
    "metric": "duels",
    "goal": 25
  },
  {
    "id": "friend1",
    "name": "Companheiros",
    "description": "Tenha 1 amizade aceita.",
    "metric": "friends",
    "goal": 1
  },
  {
    "id": "friend3",
    "name": "Grupo de exploração",
    "description": "Tenha 3 amizades aceitas.",
    "metric": "friends",
    "goal": 3
  },
  {
    "id": "friend5",
    "name": "Comunidade",
    "description": "Tenha 5 amizades aceitas.",
    "metric": "friends",
    "goal": 5
  },
  {
    "id": "closewin",
    "name": "Por um fio",
    "description": "Vença com 10 PV ou menos, por nocaute.",
    "metric": "closewin",
    "goal": 1
  },
  {
    "id": "underdog",
    "name": "Gigante derrubado",
    "description": "Vença por nocaute contra um animal de poder maior.",
    "metric": "underdog",
    "goal": 1
  }
];
export function rarity(power){const n=Number(power);if(!Number.isFinite(n)||n<1||n>50)return 'indefinida';return n<=15?'comum':n<=25?'incomum':n<=35?'raro':n<=44?'epico':'lendario';}
export const RARITY_LABEL={comum:'COMUM',incomum:'INCOMUM',raro:'RARO',epico:'ÉPICO',lendario:'LENDÁRIO',indefinida:'INDEFINIDA'};

export function cardRarity(c){return ['comum','incomum','raro','epico','lendario'].includes(c?.rarity)?c.rarity:petKey(c)?'comum':rarity(c?.power);}
