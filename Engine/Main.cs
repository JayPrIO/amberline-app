using System.Reflection;
namespace Groat
{
    // Starts LEAN's own launcher; everything else comes from the config file passed with --config.
    public static class EntryPoint
    {
        public static void Main(string[] args) => typeof(QuantConnect.Lean.Launcher.Program).GetMethod("Main", BindingFlags.Static | BindingFlags.NonPublic | BindingFlags.Public)!.Invoke(null, new object[] { args });
    }
}
