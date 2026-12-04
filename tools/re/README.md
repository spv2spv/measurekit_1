# Инструменты статического разбора (RE)

Компактный набор скриптов, которым получены [RE_PROTOCOL.md](../../Docs/RE_PROTOCOL.md),
[RE_PROPERTIES.md](../../Docs/RE_PROPERTIES.md) и [RE_CHANNELS.md](../../Docs/RE_CHANNELS.md).
Зависимостей почти нет: только `capstone` для дизассемблера.

```bash
python -m pip install capstone
export PYTHONPATH=$PWD/tools/re/.vendor   # куда положили capstone, если ставили --target
```

## Что умеют

| Скрипт | Назначение |
|---|---|
| `elfdump.py <lib> sections` | секции ELF64/ARM64 |
| `elfdump.py <lib> symbols [pattern] --out f` | `.dynsym`/`.symtab` с адресами и размерами |
| `elfdump.py <lib> strings <minlen> [pattern]` | строки из `ALLOC`-секций |
| `symscan.py <syms.txt> classes\|names\|tokens [substr]` | разбор mangled-имён без полного демута |
| `disasm.py <lib> <substr> [n]` | дизасм функции с аннотацией строковых ссылок |
| `disasm.py <lib> --addr 0x1234 [len]` | дизасм по адресу |
| `resolve.py <lib> 0xADDR...` | резолв GOT/`.data.rel.ro` слота через `.rela.dyn` |
| `resolve.py <lib> --scan <substr>` | найти слоты по имени символа (например, какие CRC импортируются) |
| `carve.py <lib> <needle> [ctx] [limit]` | hexdump вокруг строки |
| `findsym.py <dir> <substr> [--defined-only]` | поиск символа по всем `.so` в каталоге |

## Типовой сценарий

```bash
# 1. распаковать нужные библиотеки из ABI-сплита APK
unzip config.arm64_v8a.apk 'lib/arm64-v8a/*.so' -d libs

# 2. кто определяет интересующий класс
python tools/re/findsym.py libs 'sacp11MessageType'

# 3. как устроен кадр
PYTHONPATH=.vendor python tools/re/disasm.py \
    libs/libcore_protocol_1_1.so '_ZN5testo3exp4sacp6Header6decodeEPKc'

# 4. какая CRC используется
python tools/re/resolve.py libs/libcore_protocol_1_1.so --scan crc
```

## Ограничения

* только ELF64 little-endian (arm64-v8a);
* демута нет — `symscan.py` даёт компоненты имени, а не подпись C++;
* `disasm.py` не строит граф вызовов и не различает ветки: это «умный objdump»,
  а не декомпилятор;
* RTTI/vtable читаются вручную через `resolve.py` и дампы `.data.rel.ro`.
