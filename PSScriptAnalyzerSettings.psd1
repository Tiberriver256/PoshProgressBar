@{
    # CI quality gate: fail on any Error or Warning across module and tests.
    # PSUseShouldProcessForStateChangingFunctions is excluded because
    # New-ProgressBar, Write-ProgressBar, and Close-ProgressBar manage an
    # in-memory STA UI window rather than destructive system state, so -WhatIf
    # does not apply.
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
