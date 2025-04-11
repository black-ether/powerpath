param(
    [Parameter(Mandatory=$true)]
    [ValidateScript({
        if (-not (Test-Path $_ -PathType Leaf)) { throw "File '$_' does not exist or is a directory." }
        $ext = [System.IO.Path]::GetExtension($_)
        if ($ext -notin '.ps1','.psm1') { throw "Invalid file extension. Must be .ps1 or .psm1" }
        $true
    })]
    [string]$FilePath,

    [Parameter(Mandatory=$false)]
    [switch]$Full 
)

# --- Helper Function for AST Type Determination ---
function Get-ExpressionAstType {
    param(
        [Parameter(Mandatory=$true)]
        [System.Management.Automation.Language.Ast]$AstNode
    )

    # Handle pipelines by analyzing the last element
    if ($AstNode -is [System.Management.Automation.Language.PipelineAst]) {
        if ($AstNode.PipelineElements.Count -eq 0) { return 'System.Void' } # Empty pipeline
        $lastElement = $AstNode.PipelineElements[-1]
        if ($lastElement -is [System.Management.Automation.Language.AssignmentStatementAst]) {
           return Get-ExpressionAstType -AstNode $lastElement.Right
        } elseif ($lastElement -is [System.Management.Automation.Language.CommandExpressionAst]) {
             return Get-ExpressionAstType -AstNode $lastElement.Expression
        } elseif ($lastElement -is [System.Management.Automation.Language.CommandAst]) {
             return Get-ExpressionAstType -AstNode $lastElement
        }
        # Add more pipeline element types if needed (e.g., RedirectionAst)
        elseif ($lastElement -is [System.Management.Automation.Language.ExpressionAst]) {
            return Get-ExpressionAstType -AstNode $lastElement
        }
    }

    # Attempt to get the static type first
    try {
        $staticType = $AstNode.StaticType
        if ($staticType -and $staticType.FullName -ne 'System.Object') {
            if ($staticType.IsGenericType) {
                $genericArgs = $staticType.GetGenericArguments() | ForEach-Object { $_.Name }
                return "$($staticType.Name.Split('`')[0])[$($genericArgs -join ',')]"
            } else {
                return $staticType.FullName
            }
        }
    } catch { } # Ignore errors

    # Infer type based on the specific AST node type
    switch ($AstNode.GetType().Name) {
        'StringConstantExpressionAst' { return 'System.String' }
        'StringExpressionAst'         { return 'System.String' }
        'NumberConstantExpressionAst' { return $AstNode.StaticType.FullName }
        'VariableExpressionAst'       { return $AstNode.StaticType.FullName } # Best effort, often System.Object
        'TypeExpressionAst'           { return "System.Type ($($AstNode.TypeName.FullName))" }
        'BoolConstantExpressionAst'   { return 'System.Boolean' }
        'ArrayLiteralAst'             { return 'System.Object[]' }
        'ArrayExpressionAst'          { return 'System.Object[]' }
        'HashtableAst'                { return 'System.Collections.Hashtable' }
        'ConvertExpressionAst'        { return $AstNode.Type.TypeName.FullName }
        'ParenExpressionAst'          { return Get-ExpressionAstType -AstNode $AstNode.Pipeline }
        'MemberExpressionAst'         { return $AstNode.StaticType.FullName } # Best effort
        'InvokeMemberExpressionAst'   { return $AstNode.StaticType.FullName } # Best effort
        'CommandExpressionAst'        { return (Get-CommandType -CommandName $AstNode.CommandElements[0].Value) }
        'BinaryExpressionAst'         { return (Get-CommandType -CommandName $AstNode.CommandElements[0].Value) }
        'UnaryExpressionAst'          { return (Get-CommandType -CommandName $AstNode.CommandElements[0].Value) }
        'IndexExpressionAst'          { return (Get-CommandType -CommandName $AstNode.CommandElements[0].Value) }
        'CastExpressionAst'           { return $AstNode.Type.TypeName.FullName }
        'SubExpressionAst'            { return Get-ExpressionAstType -AstNode $AstNode.Pipeline }
        'ScriptBlockAst'              { return Get-ExpressionAstType -AstNode $AstNode.Pipeline }
        'PipelineAst'                 { return Get-ExpressionAstType -AstNode $AstNode.Pipeline }
        'AttributedExpressionAst'     { return Get-ExpressionAstType -AstNode $AstNode.Pipeline }
        'NullLiteralAst'              { return 'System.Object' }
        'CommandAst'                  {
            $commandName = $AstNode.GetCommandName()
            if ($commandName) {
                # Handle known commands with predictable output types
                switch -Wildcard ($commandName.ToLower()) {
                   'new-object' {
                       $typeNameArg = $AstNode.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -eq 'TypeName' } | Select-Object -First 1
                       if ($typeNameArg -and $typeNameArg.Argument -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                           return $typeNameArg.Argument.Value
                       }
                       return 'System.Object'
                   }
                   # -common cmdlets-
                   'get-process'    { return 'System.Diagnostics.Process[]' }
                   'get-service'    { return 'System.ServiceProcess.ServiceController[]' }
                   'get-item'       { return 'System.Object' } # Varies wildly (FileInfo, DirectoryInfo, RegistryKey, etc.)
                   'get-content'    { return 'System.String[]' } # Common case, could be bytes
                   'get-date'       { return 'System.DateTime' }
                   'test-path'      { return 'System.Boolean' }
                   'write-host'     { return 'System.Void' }
                   'get-childitem'  { return 'System.Object[]' } # Files, directories, etc. (FileInfo/DirectoryInfo mixed)
                   'get-command'    { return 'System.Management.Automation.CommandInfo[]' }
                   'get-help'       { return 'System.Management.Automation.HelpInfo' }
                   'write-output'   { return 'System.Object' } # Returns input object(s) as-is
                   'measure-command' { return 'System.TimeSpan' }
                   'get-uiculture'  { return 'System.Globalization.CultureInfo' }
                   'start-service'  { return 'System.ServiceProcess.ServiceController' } # Same as Get-Service
                   'stop-service'   { return 'System.ServiceProcess.ServiceController' }
                   'get-netadapter' { return 'Microsoft.WSMan.Management.NetworkAdapter' }
                   'get-winevent'   { return 'System.Diagnostics.Eventing.Reader.EventRecord[]' }
                   'add-type'       { return 'System.Type[]' } # Types created
                   'get-random'     { return 'System.Int32' } # Default is integer
                   'test-connection' { return 'System.Object[]' } # Varies based on parameters (ManagementObject or PSObject)
                   'start-process'  { return 'System.Diagnostics.Process' }
                   'get-itemproperty' { return 'System.Object' } # Depends on the item's property
                   'get-location'   { return 'System.Management.Automation.PathInfo' }
                   'invoke-webrequest' { return 'Microsoft.PowerShell.Commands.WebResponseObject' } # Common web response object
                   'get-event'      { return 'System.Diagnostics.Eventing.Reader.EventRecord[]' }
                   'get-type'       { return 'System.Type' } # Returns a .NET type object
                   'convertto-json' { return 'System.String' }
                   'convertfrom-json' { return 'System.Object' } # Depends on input structure
                   'get-eventlog'   { return 'System.Diagnostics.EventLogEntry[]' } # Older event logs
                   'get-alias'      { return 'System.Management.Automation.AliasInfo' }
                   'get-variable'   { return 'System.Management.Automation.VariableValue' }
                   'get-member'     { return 'System.Management.Automation.PSMemberInfo' }
                   'get-clipboard'  { return 'System.Object' } # Depends on clipboard content
                   'get-date'       { return 'System.DateTime' } # Already listed but included again for clarity
                   'write-output'   {
                       $inputArg = $AstNode.CommandElements | Where-Object { $_ -isnot [System.Management.Automation.Language.CommandParameterAst] } | Select-Object -Skip 1 -First 1
                       if ($inputArg) { return Get-ExpressionAstType -AstNode $inputArg }
                       return 'System.Object' # Unknown input passed through
                   }
                   'out-null'       { return 'System.Void' }
                    default         { return "System.Object" } # Unknown command output type
               }
            } else { return "System.Object" } # Dynamic invocation (&, .)
        }
        'AssignmentStatementAst'      { return Get-ExpressionAstType -AstNode $AstNode.Right }
        # Add more AST types as needed (e.g., TernaryExpressionAst)
        default { return 'System.Object' } # Fallback
    }
}
# --- End Helper Function ---

# --- Main Script Logic ---
try {
    $resolvedPath = Resolve-Path -Path $FilePath -ErrorAction Stop
    $fileContent = Get-Content -Path $resolvedPath -Raw -ErrorAction Stop
    $parseErrors = $null
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($fileContent, [ref]$tokens, [ref]$parseErrors)

    if ($parseErrors.Count -gt 0) {
        Write-Warning "Errors encountered during parsing for '$FilePath':"
        $parseErrors | ForEach-Object { Write-Warning $_.ToString() }
    }
}
catch {
    Write-Error "Error reading or parsing file '$FilePath': $_"
    exit 1
}

$functions = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
$resultsList = [System.Collections.Generic.List[PSCustomObject]]::new()

foreach ($func in $functions) {

    # 1. Extract Parameters (Conditional based on -Full flag)
    $params = @()
    $paramAsts = $func.Parameters ?? $func.Body.ParamBlock?.Parameters
    if ($paramAsts) {
        if ($Full) {
            # --- FULL LOGIC ---
            $paramsArray = [System.Collections.Generic.List[string]]::new() # Use a list for clarity
            foreach ($param in $paramAsts) {
                $type = try { $param.StaticType.FullName } catch { 'System.Object' }
                $varName = $param.Name.VariablePath.UserPath
                $paramString = "[$type] `$$varName"
                if ($param.DefaultValue) { $paramString += " = $($param.DefaultValue.Extent.Text)" }
                $attrs = $param.Attributes | Where-Object { $_.TypeName.Name -match '^Validate.*' }
                if ($attrs) { $paramString += " [$($attrs.TypeName.Name -join ', ')]" }
                $paramsArray.Add($paramString)
            }
            # Join the detailed strings for the output
            $params = $paramsArray -join ( "`n  `│ ") 
            if ($params) { $params = "`n  `│ " + $params} 
    
        } else {
            # --- DEFAULT LOGIC ---
            $typeList = [System.Collections.Generic.List[string]]::new()
            $lastParamName = $null 
            foreach ($param in $paramAsts) {
                # Get the short type name
                $type = try { $param.StaticType.Name } catch { 'object' }
                $typeList.Add($type)
                $lastParamName = $param.Name.VariablePath.UserPath
            }
    
            # --- Construct the final simplified string AFTER the loop ---
            if ($typeList.Count -gt 0) {
                $resultString = $typeList -join ', '
                if ($lastParamName) {
                     $resultString += " $lastParamName" 
                }
                $params = $resultString
            } else {
                $params = "N/A" 
            }
        }
    } else {
         $params = "N/A" # Or ""
    }
    $parametersString = if ($params.Count -gt 0) { $params -join "; " } else { '(None)' }

    # 2. Get Declared OutputType
    $outputTypeNames = $func.Attributes | Where-Object { $_.TypeName.Name -eq 'OutputType' } | ForEach-Object {
        $_.PositionalArguments | ForEach-Object {
            if ($_ -is [System.Management.Automation.Language.TypeExpressionAst]) {
                $_.TypeName.Name
            }
            else { $_.ToString().Trim("'",'"') }
        }
    }
    if (-not $outputTypeNames) {
        $outputTypeNames = if ($func.Body.Extent.Text -match '\[OutputType\(([^)]+)\)\]') {
            $matches[1].Split(',') | ForEach-Object { $_.Trim("'`"[] ") }
        }
    }
    $outputTypeString = if ($outputTypeNames.Count -gt 0) { $outputTypeNames -join ', ' } else { 'N/A' }


    # Initialize variables for AST/Heuristic analysis (always run for -Full, but only used if no OutputType)
    $astDeterminedTypeString = 'N/A'
    $astReturnTypes = @{ Explicit = @(); Implicit = $null; ExplicitSources = @(); ImplicitSource = $null }
    $heuristicType = $null
    $inferredType = 'N/A' 
    $inferredTypeSource = '[None]' 

    # --- Conditional Analysis ---
    if ($outputTypeNames.Count -eq 0 -or $Full) {

        # 3. AST-Based Return Type Analysis
        $allReturnAstNodes = @()
        $explicitReturnStatements = $func.Body.FindAll({ $args[0] -is [System.Management.Automation.Language.ReturnStatementAst] }, $true)
        foreach ($returnStmt in $explicitReturnStatements) {
            $allReturnAstNodes += $returnStmt
            $returnPipeline = $returnStmt.Pipeline
            if ($returnPipeline) {
                $type = Get-ExpressionAstType -AstNode $returnPipeline
                $astReturnTypes.Explicit += $type
                $astReturnTypes.ExplicitSources += $returnPipeline.Extent.Text.Trim()
            } else {
                $astReturnTypes.Explicit += 'System.Void'
                $astReturnTypes.ExplicitSources += '(return)'
            }
        }

        # Find potential implicit return (last statement in the effective block)
        $scriptBlockAst = $func.Body
        $lastStatement = $null
        if ($scriptBlockAst.EndBlock?.Statements.Count -gt 0) { $lastStatement = $scriptBlockAst.EndBlock.Statements[-1] }
        elseif ($scriptBlockAst.ProcessBlock?.Statements.Count -gt 0) { $lastStatement = $scriptBlockAst.ProcessBlock.Statements[-1] }
        elseif ($scriptBlockAst.BeginBlock?.Statements.Count -gt 0 -and !$scriptBlockAst.ProcessBlock -and !$scriptBlockAst.EndBlock) { $lastStatement = $scriptBlockAst.BeginBlock.Statements[-1] }
        elseif ($scriptBlockAst.Statements.Count -gt 0 -and !$scriptBlockAst.BeginBlock -and !$scriptBlockAst.ProcessBlock -and !$scriptBlockAst.EndBlock) { $lastStatement = $scriptBlockAst.Statements[-1] }

        # Analyze the last statement if it's not an explicit return already processed
        if ($lastStatement -and $lastStatement -notin $allReturnAstNodes) {
            if ($lastStatement -is [System.Management.Automation.Language.ExpressionAst] `
                -or $lastStatement -is [System.Management.Automation.Language.PipelineAst] `
                -or $lastStatement -is [System.Management.Automation.Language.CommandAst] `
                -or $lastStatement -is [System.Management.Automation.Language.AssignmentStatementAst]) {

                $implicitType = Get-ExpressionAstType -AstNode $lastStatement
                if ($implicitType -ne 'System.Void') {
                    $astReturnTypes.Implicit = $implicitType
                    $astReturnTypes.ImplicitSource = $lastStatement.Extent.Text.Trim()
                }
            }
        }

        # Combine all determined types
        $allAstTypes = @() + $astReturnTypes.Explicit
        if ($astReturnTypes.Implicit) { $allAstTypes += $astReturnTypes.Implicit }
        $uniqueAstTypes = $allAstTypes | Select-Object -Unique | Where-Object { $_ -ne $null -and $_ -ne '' }
        if ($uniqueAstTypes.Count -gt 1) {
            $nonVoidTypes = $uniqueAstTypes | Where-Object { $_ -ne 'System.Void' }
            if ($nonVoidTypes.Count -gt 0) { $uniqueAstTypes = $nonVoidTypes }
        }
        if ($uniqueAstTypes.Count -gt 1) {
            $specificTypes = $uniqueAstTypes | Where-Object { $_ -ne 'System.Object' }
            if ($specificTypes.Count -gt 0) { $uniqueAstTypes = $specificTypes }
        }
        $astDeterminedTypeString = if ($uniqueAstTypes.Count -gt 0) { $uniqueAstTypes -join ' | ' } else { 'System.Void' } # Default to Void if nothing found

        # 4. Name-Based Heuristics (Low priority fallback)
        if ($astDeterminedTypeString -eq 'System.Object' -or $astDeterminedTypeString -eq 'System.Void') { # Only apply if AST analysis was generic/void
            $heuristicType = switch -Wildcard ($func.Name.ToLower()) {
                'get-*'         { 'System.Object' }
                'test-*'        { 'System.Boolean' }
                'new-*'         { 'System.Object' }
                'convertto-*'   { 'System.String' }
                'format-*'      { 'System.String' }
                'set-*'         { 'System.Object' }
                'add-*'         { 'System.Object' }
                'remove-*'      { 'System.Object' }
                'start-*'       { 'System.Object' }
                'stop-*'        { 'System.Object' }
                'enable-*'      { 'System.Object' } 
                'disable-*'     { 'System.Object' }  
                'send-*'        { 'System.Boolean' } 
                'install-*'     { 'System.Boolean' } 
                'uninstall-*'   { 'System.Boolean' } 
                'publish-*'     { 'System.Boolean' } 
                'unpublish-*'   { 'System.Boolean' } 
                'save-*'        { 'System.String' }  
                'import-*'      { 'System.Object' }  
                'export-*'      { 'System.Void' }    
                'read-*'        { 'System.String' }  
                'join-*'        { 'System.String' }  
                'split-*'       { 'System.String[]' }
                'measure-*'     { 'System.Object' }  
                'compare-*'     { 'System.Object' }  
                'where-*'       { 'System.Object[]' }
                'convertfrom-*' { 'System.Object' }  
                'select-*'      { 'System.Object' }  
                'find-*'        { 'System.Object' }  
                'update-*'      { 'System.Object' }  
                'trace-*'       { 'System.Object' }  
                'write-*'       { 'System.Void' }    
                 default        { $null }
            }
        }
    } 

    # 5. Inferred Type Resolution Hierarchy
    if ($outputTypeNames.Count -gt 0) {
        $inferredType = $outputTypeNames -join ' | '
        $inferredTypeSource = "[OutputType Attribute]"
    } elseif ($astDeterminedTypeString -ne 'System.Object' -and $astDeterminedTypeString -ne 'System.Void' -and $astDeterminedTypeString -ne 'N/A') {
        $inferredType = $astDeterminedTypeString
        $inferredTypeSource = "[AST Analysis]"
    } elseif ($heuristicType) {
        $inferredType = $heuristicType
        $inferredTypeSource = "[Name Heuristic]"
    } else {
        # Fallback to the AST result even if it was Object or Void, only if analysis ran
        if ($astDeterminedTypeString -ne 'N/A') {
            $inferredType = $astDeterminedTypeString
            $inferredTypeSource = "[AST Analysis Fallback]"
        } else {
            # Should only happen if OutputType was present AND -Full was not specified
            $inferredType = $outputTypeString # Use OutputType again if AST wasn't run
            $inferredTypeSource = "[OutputType Attribute]"
        }
    }
     # Ensure final type is never N/A if OutputType was N/A and no other types found
     if ($inferredType -eq 'N/A') {
         $inferredType = 'System.Void'
         $inferredTypeSource = '[Default/Void]'
     }


    # 6. Construct the result object (always include all fields for potential -Full output)
    $resultObj = [PSCustomObject]@{
        FunctionName          = $func.Name
        Parameters            = $parametersString 
        DeclaredOutputType    = $outputTypeString
        InferredType          = $inferredType          
        # Fields for -Full output
        AstDeterminedTypes    = $astDeterminedTypeString
        ExplicitReturnSources = $astReturnTypes.ExplicitSources -join (",`n" + "     ") # Formatted for display
        ImplicitReturnSource  = $astReturnTypes.ImplicitSource
        HeuristicType         = $heuristicType ?? 'N/A'
        InferredTypeSource    = $inferredTypeSource   
    }
    $resultsList.Add($resultObj)

} # End foreach function

# --- Display Results ---
Write-Host "`n=== Function Analysis Results ===" -ForegroundColor Cyan
Write-Host "Analyzed file: $resolvedPath`n" -ForegroundColor Gray

if ($resultsList.Count -eq 0) {
    Write-Host "No functions found in the script." -ForegroundColor Yellow
} else {
    if ($Full) {
        # Detailed Output (-Full)
        foreach ($item in $resultsList) {
            Write-Host "» Function: $($item.FunctionName)" -ForegroundColor Yellow
            Write-Host "  ├─ Parameters:" -ForegroundColor DarkGray
            Write-Host "  │ $($item.Parameters -replace '; ', ([System.Environment]::NewLine + "  │ "))" -ForegroundColor Gray # Adjust format for detail
            Write-Host "  ├─ Declared OutputType:" -ForegroundColor DarkGray
            Write-Host "  │ $($item.DeclaredOutputType)" -ForegroundColor Gray
            Write-Host "  ├─ AST Return Analysis:" -ForegroundColor DarkGray
            Write-Host "  │  ├─ Determined Types: $($item.AstDeterminedTypes)" -ForegroundColor Gray
            if ($item.ExplicitReturnSources) {
                Write-Host "  │  ├─ Explicit Sources:" -ForegroundColor DarkGray
                Write-Host "  │  │    $($item.ExplicitReturnSources)" -ForegroundColor DarkCyan
            } else { Write-Host "  │  ├─ Explicit Sources: (None)" -ForegroundColor DarkGray }
            if ($item.ImplicitReturnSource) {
                 Write-Host "  │  └─ Implicit Source: $($item.ImplicitReturnSource)" -ForegroundColor DarkCyan
            } else { Write-Host "  │  └─ Implicit Source: (None)" -ForegroundColor DarkGray }
            Write-Host "  ├─ Name Heuristic Type:" -ForegroundColor DarkGray
            Write-Host "  │ $($item.HeuristicType)" -ForegroundColor Gray
            Write-Host "  └─ Inferred Type:" -ForegroundColor Green # Renamed from "Final Type Determination"
            Write-Host "     $($item.InferredType) $($item.InferredTypeSource)`n" -ForegroundColor White # Use Renamed Properties
        }
    } else {
        # Default Output (Format-List style)
        foreach ($item in $resultsList) {
            $item | Select-Object FunctionName, Parameters, DeclaredOutputType, InferredType | Format-List
        }
    }
}