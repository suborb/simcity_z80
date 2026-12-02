; What z88dk's PC-8001 tile backend needs that the game's crt gives it, for run.py: the interrupt stubs (interrupts are not modelled).
        SECTION code_user
        PUBLIC  l_push_di, l_pop_ei
l_push_di:
l_pop_ei:       ret
