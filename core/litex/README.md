# Installation

Для воспроизводимой генерации gateware нужен Python 3.10: у закреплённого
Migen на Python 3.11+ меняется восстановление имён сигналов. Версии всех
LiteX-зависимостей зафиксированы в `requirements.txt`.

```bash
python3.10 -m venv ~/.venv/m4pocket-litex
~/.venv/m4pocket-litex/bin/pip install -r requirements.txt
make build2 PYTHON=~/.venv/m4pocket-litex/bin/python
```

Для полной сборки BIOS также нужен RISC-V GCC. Для проверки только генерации
Verilog можно добавить `--no-compile` к вызову `analogue_pocket.py`; при этом
пустая BIOS ROM не заменяет сохранённую `build/litex/gateware/litex_rom.init`.

```bash
cargo install svd2rust
cargo install cargo-binutils
rustup component add llvm-tools-preview
```