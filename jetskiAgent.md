# Jetski Agent — патчи и заметки

## Что это

`jetskiAgent` — встроенный UI-компонент Antigravity (Google DeepMind), отвечающий за окно **Agent** (чат с AI). Внутреннее кодовое имя — **Jetski Agent**.

Это React-приложение (~11 МБ минифицированного JS), работающее внутри Electron. Располагается в:
```
/Applications/Antigravity.app/Contents/Resources/app/out/jetskiAgent/
```

## Файлы

| Файл | Описание |
|------|----------|
| `main.js` | Основной бандл Agent (минифицированный, ~11 МБ) |
| `main.css` | Стили Agent |
| `jetskiMain.tailwind.css` | Tailwind-стили |
| `bootstrap.js` | Загрузчик workbench (копия `jetskiAgent.js`) |
| `workbench-jetski-agent.html` | HTML-оболочка |

## Патчи

### 1. Per-window выбор модели (`patch-model-selector.sh`)

**Проблема:** Выбор модели в дропдауне внизу Agent-окна синхронизируется между всеми окнами Antigravity. Меняешь модель в одном окне — она автоматически переключается во всех остальных.

**Причина:** Синхронизация идёт на **двух уровнях** через USS (Unified State Sync):

1. **Workbench** (`workbench.desktop.main.js`) — метод `Gb()` подписывается на USS-топик `"uss-modelPreferences"` и вызывает `setSelectedModel()` для всего окна. **Это основной механизм.**
2. **JetskiAgent** (`jetskiAgent/main.js`) — функция `Rln` обновляет React-дропдаун при получении USS-события. Вторичный приёмник.

Модель хранится в глобальном USS-ключе `"last_selected_agent_model_sentinel_key"`.

**Решение:** Заnoop'ить оба приёмника — `Gb()` и `Rln`. Отправка сообщений работает корректно — модель берётся из React state дропдауна (`currentModelConfig` из контекста `zX()`), а не из USS напрямую.

**Применение:**
```bash
./jetskiAgent/patch-model-selector.sh          # применить
./jetskiAgent/patch-model-selector.sh --check  # проверить статус
./jetskiAgent/patch-model-selector.sh --revert # откатить
```

**⚠️ После обновления Antigravity** патч слетит и его нужно применить заново. Если после обновления изменились имена переменных в минифицированном коде, скрипт сообщит об этом — нужно будет найти новые сигнатуры и обновить скрипт.

### Архитектура синхронизации модели (для справки)

```
User selects model in dropdown
  → setLastSelectedAgentModel(model)
    → pushUpdate({type: "setLastSelectedAgentModel", model})
      → USS IPC channel "unifiedStateSync"
        → Main Process broadcasts to all windows
          → Gb() in workbench.desktop.main.js  ← ПАТЧ 1 (основной)
            → setSelectedModel() обновляет state окна
          → Rln hook in jetskiAgent/main.js    ← ПАТЧ 2 (вторичный)
            → setModelConfig() обновляет React-дропдаун
```

Функция `hRe` определяет модель при отправке сообщения:
```javascript
hRe = (conversationId) => {
    let { currentModelConfig } = zX();  // из React-контекста дропдауна
    // проверяет battle mode per-conversation override...
    return currentModelConfig;  // ← берёт из дропдауна, НЕ из USS
};
```
